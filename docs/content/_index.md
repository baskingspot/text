+++
title = "text"
+++

Unicode character data and algorithms in Zig, generated from the Unicode Character Database.

`std.unicode` has the UTF-8 codecs and no character tables. text answers what a code point is, how text is normalized, where graphemes, words, and sentences end, where a line may wrap, and how a bidirectional paragraph resolves. Every table comes from the Unicode Character Database at the release `unicode.version` names, except the word weights for Thai, Lao, Khmer, and Burmese. `tools/gen.zig` generates the tables, and they are checked in.

The modules follow the Unicode algorithms: `unicode` holds the character properties, `normalize` implements UAX #15, `segment` implements UAX #29, `linebreak` implements UAX #14, and `bidi` implements UAX #9. A code point is a `u21` from 0 through `unicode.max_code_point`. Surrogates are included, and a larger value is a programming error.

- [Character data](#character-data): `unicode.category`, `unicode.isLetter`, `unicode.script`, `unicode.isIdStart`, `unicode.joiningType`, and `unicode.verticalOrientation` answer properties from the Unicode 18.0.0 tables.
- [Case mapping](#case-mapping): `unicode.toUpper` and the `Full` forms map one code point, `unicode.lower` applies Final_Sigma, and `unicode.fold` folds a string to `[]u21`.
- [Normalization](#normalization): `normalize.normalize` produces NFC, NFD, NFKC, and NFKD, and `composePair` and `decomposeStep` move one step without an allocator.
- [Segmentation](#segmentation): `segment.graphemes` iterates UTF-8 clusters, `segment.words` and `segment.sentences` split code points, and `segment.isEmoji` decides how to draw a cluster.
- [Line breaking](#line-breaking): `linebreak.Iterator` returns the end of each unbreakable piece over UTF-8, with optional `words` for Thai, Lao, Khmer, and Burmese.
- [Bidirectional text](#bidirectional-text): `bidi.resolve` sets explicit and implicit levels for one paragraph and `bidi.reorder` orders each line, both into caller buffers.
- [Limits](#limits): the locale rules, properties, and rendering steps that text does not implement.

The [API reference](api/) documents every public symbol.

# Getting started

## Install

Add the package to `build.zig.zon`:

```sh
zig fetch --save https://baskingspot.dev/text/v0.1.0.tar.gz
```

Then wire the module in `build.zig`:

```zig
const text = b.dependency("text", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("text", text.module("text"));
```

text builds with Zig 0.17 only.

## Import it

```zig
const text = @import("text");
```

`std` has no top-level `text` namespace, so the import name does not collide.

## Read the examples

`docs/examples/root.zig` exercises every example in this guide. `just test` compiles and runs it with the module's own tests.

# Character data

`unicode` holds the properties of one code point. Every table comes from Unicode 18.0.0, the release `unicode.version` names.

## General category

`unicode.category(cp)` returns a `Category`, from `Lu` to `Cn`. A code point with no explicit entry in `UnicodeData.txt` is `.Cn`.

The group predicates answer whether a category is in a group: `isLetter`, `isMark`, `isNumber`, `isPunctuation`, `isSymbol`, `isSeparator`, and `isOther`. `isControl`, `isSurrogate`, `isPrivateUse`, and `isUnassigned` answer one category, and `isAssigned` is true for every category except `.Cn`.

## Identifiers and white space

`unicode.isWhiteSpace(cp)` is the White_Space property from `PropList.txt`. It covers ASCII space and tab, the line breaks, the no-break spaces, and the Unicode spaces. It excludes U+200B.

`unicode.isIdStart(cp)` and `unicode.isIdContinue(cp)` are the UAX #31 properties. `isXidStart` and `isXidContinue` are the NFKC-closed forms. `_` and `$` are not ID_Start; a language that allows them adds that rule itself.

`unicode.isCased(cp)` and `unicode.isCaseIgnorable(cp)` are the Cased and Case_Ignorable properties. Case mapping uses them for the Final_Sigma rule.

## Scripts, blocks, and writing properties

`unicode.script(cp)` returns the `Script` property. `unicode.scriptCode(script)` returns the ISO 15924 code as four bytes, such as `Latn`, `Zinh`, or `Zzzz`.

`unicode.block(cp)` returns the `Block` property. `unicode.blockRange(block)` returns the inclusive `start` and `end` code points of a block, or null for `.No_Block`.

`unicode.joiningType(cp)` returns the `Joining_Type` property, which decides the forms of Arabic letters and of others that connect.

`unicode.verticalOrientation(cp)` returns the `Vertical_Orientation` property of UAX #50. Kanji, most kana, and Hangul are `.upright`. Latin letters, digits, and Arabic are `.rotated` by 90 degrees clockwise. The others take the vertical form of the font. One without a form stands upright when it is `.transformed_upright`, such as `、` and `っ`, and is rotated when it is `.transformed_rotated`, such as `「` and `ー`. Private-use code points are `.upright`, and so are unassigned code points in the ranges for East Asian text.

```zig
const cp: u21 = 0x03B1;
try std.testing.expectEqual(text.unicode.Script.Greek, text.unicode.script(cp));
try std.testing.expectEqualStrings("Latn", &text.unicode.scriptCode(.Latin));
```

# Case mapping

`unicode` maps code points and strings with the root locale. Case mapping does not segment words.

## Simple mappings

`unicode.toUpper(cp)`, `toLower(cp)`, and `toTitle(cp)` are the simple one-to-one mappings from `UnicodeData.txt`. Each returns `cp` when there is no mapping.

Simple mappings do not expand. `toUpper(0x00DF)` returns `0x00DF`, because the full uppercase of `ß` is `SS`. `toLower(0x0130)` returns `i`, while `toLowerFull` expands to `i` followed by U+0307.

## Full mappings and strings

`unicode.toUpperFull(cp, &buf)`, `toLowerFull`, and `toTitleFull` write the full mapping into a caller `[3]u21` buffer and return a slice into it. A mapping expands to at most three code points.

`unicode.upper(allocator, input)`, `lower`, `title`, and `fold` map a `[]const u21` and return an owned `[]u21` that the caller frees.

`lower` applies the Final_Sigma rule. A sigma at the end of a cased word becomes `ς` (U+03C2), while a medial or lone sigma becomes `σ` (U+03C3). The rule uses `isCased` and `isCaseIgnorable`, and it skips case-ignorable characters when it looks for a cased neighbor.

`unicode.title` maps each code point with `toTitleFull`. Word-aware title casing belongs to the caller.

```zig
var buf: [3]u21 = undefined;
const upper = text.unicode.toUpperFull(0x00DF, &buf);
try std.testing.expectEqualSlices(u21, &.{ 'S', 'S' }, upper);

const lower = try text.unicode.lower(gpa, &.{ 0x0391, 0x03A3 });
defer gpa.free(lower);
try std.testing.expectEqualSlices(u21, &.{ 0x03B1, 0x03C2 }, lower);
```

## Case folding

`unicode.foldFull(cp, &buf)` is full case folding for one code point, and `unicode.foldSimple(cp)` is the simple mapping. `unicode.fold(allocator, input)` folds a string.

Use `fold` to compare text without case. `foldFull(0x00DF, &buf)` returns `s` `s`, while `foldSimple(0x00DF)` returns `0x00DF`.

# Normalization

`normalize` implements UAX #15 over code points. A UTF-8 caller decodes to `[]u21` and encodes the result.

## Normalize a sequence

`normalize.normalize(allocator, form, input)` returns an owned `[]u21` for `.nfc`, `.nfd`, `.nfkc`, or `.nfkd`. The caller frees the result. Canonical ordering sorts marks by combining class, Hangul syllables compose and decompose algorithmically, and the compatibility forms apply the compatibility mappings.

`normalize.isNormalized(allocator, form, input)` normalizes `input` and compares it with the result. It allocates and frees the temporary sequence, so it is not a quick check. `normalize.combiningClass(cp)` returns the canonical combining class; code points with no entry are 0.

```zig
const decomposed = try text.normalize.normalize(gpa, .nfd, &.{0x00C5});
defer gpa.free(decomposed);
try std.testing.expectEqualSlices(u21, &.{ 'A', 0x030A }, decomposed);
try std.testing.expectEqual(@as(u21, 0x00C5), text.normalize.composePair('A', 0x030A).?);
```

## Compose and decompose single steps

`normalize.composePair(first, second)` returns the composite that NFC makes from two code points, or null. It does not check whether a mark between them blocks composition; the caller does. `normalize.decomposePair(cp)` returns the pair that `composePair` reverses, or null. The first code point of the pair can be a composite too, and a decomposition that NFC does not reverse returns null.

`normalize.isCompositionExcluded(cp)` is the Full_Composition_Exclusion property: NFC never keeps this code point. It is a duplicate, such as the ohm sign at U+2126, or it stays in parts, such as U+0958.

`normalize.decomposeStep(cp)` returns one canonical decomposition step as `{ first, second }`, with `second` null for a singleton duplicate, or null when `cp` has no decomposition. It includes what NFC does not reverse, such as the singleton U+212B and the exclusion U+0958. It needs no allocator and no compatibility data; a compatibility decomposition such as the `fi` ligature returns null.

```zig
try std.testing.expect(text.normalize.isCompositionExcluded(0x212B));
try std.testing.expectEqual(@as(u8, 230), text.normalize.combiningClass(0x0301));
```

# Segmentation

`segment` implements UAX #29: extended grapheme clusters over UTF-8, and words and sentences over code points. The iterators return slices of the input and allocate nothing.

## Grapheme clusters

Grapheme functions take valid UTF-8 and use byte offsets. `segment.graphemes(input)` returns a `Graphemes` iterator whose `next()` returns the next cluster as `[]const u8`, or null.

`segment.isGraphemeBoundary(input, index)` answers for one byte offset. The start and end of nonempty text are boundaries. Empty text has no boundaries. An offset inside a code point or past the end is not a boundary.

`segment.nextGraphemeBoundary(input, index)` and `previousGraphemeBoundary(input, index)` move to the next and previous boundary. Both take the start of a code point, or the end of the text. `graphemeEnd(input, start)` returns the end of the cluster that starts at a boundary, and `graphemeStart(input, end)` returns the start of the cluster that ends at a boundary. Both are faster than the general search when the caller knows the boundary.

`segment.repairGraphemes(left, right)` returns how many bytes of `right` belong to the last cluster of `left` when `right` follows it. After an edit, segment again from that offset until a boundary is one that `right` had on its own. The clusters after that boundary did not change. In a row of flags, it can be the end of the row. Each side must be valid UTF-8.

`segment.isEmoji(cluster)` answers whether UTS #51 shows one valid cluster as an emoji. A variation selector wins when present, and otherwise the first character and any joined sequence decide. A lone skin tone or regional indicator is an emoji. `❤` without U+FE0F, and `❤` with U+FE0E, are not emoji.

The property accessors are `segment.graphemeBreak(cp)`, `segment.indicConjunctBreak(cp)`, and `segment.isExtendedPictographic(cp)`.

```zig
var clusters = text.segment.graphemes("e\u{0301}x");
try std.testing.expectEqualStrings("e\u{0301}", clusters.next().?);
try std.testing.expectEqualStrings("x", clusters.next().?);
try std.testing.expect(text.segment.isGraphemeBoundary("e\u{0301}x", 3));
try std.testing.expectEqual(@as(usize, 2), text.segment.repairGraphemes("e", "\u{0301}x"));
```

## Words and sentences

`segment.words(input)` and `segment.sentences(input)` take `[]const u21` code points and return iterators whose `next()` returns `[]const u21`.

`segment.isWordBoundary(input, index)` and `segment.isSentenceBoundary(input, index)` answer whether a boundary falls before `input[index]`. The start and end of nonempty text are boundaries. An index past the end is not a boundary. Use an iterator to visit every boundary: a predicate can look back over a long run, such as a row of regional indicators.

Words follow the UAX #29 word boundaries. Spaces and most punctuation are segments of their own. Punctuation inside a word or a number does not split it, so `can't` and `3.14` are one segment each. Sentences follow the UAX #29 sentence boundaries.

The properties are `segment.wordBreak(cp)` and `segment.sentenceBreak(cp)`.

```zig
var words = text.segment.words(&.{ 'h', 'i', ' ', 'y', 'o', 'u' });
try std.testing.expectEqualSlices(u21, &.{ 'h', 'i' }, words.next().?);
try std.testing.expectEqualSlices(u21, &.{' '}, words.next().?);
```

# Line breaking

`linebreak` implements UAX #14 over valid UTF-8. It allocates nothing and reads the text once. It finds where a line may break and does not hyphenate words.

## Find break opportunities

`linebreak.Iterator(options)` names the iterator type, and `.init(text)` creates one. `next()` returns the exclusive end byte of the next piece that must stay on one line, or null after the last piece. Each returned end is where a new line may start. A hard line break ends its piece like any other. To tell a hard break from an optional one, read the class of the last character of the piece. `.BK`, `.CR`, `.LF`, and `.NL` are hard breaks. The last piece ends at `text.len`.

`linebreak.Options` has one field, `words: bool`, with no default. `Iterator(.{ .words = false })` breaks by the UAX #14 rules. `Iterator(.{ .words = true })` also breaks between words of Thai, Lao, Khmer, and Burmese; see the next section.

`nextBefore(limit)` returns only ends before `limit` and the end of the text, and returns null once they are found. A later call with a higher limit continues from the same place. A limit past the end of the text means the end. A copy of the iterator resumes with the context of the text before it. `reach` is a byte offset. No end so far depends on that byte or any byte after it, except the end of the text. If the length of the text mattered to another end, `reach` is past the end of the text.

One choice goes beyond the default rules of UAX #14. Rule LB25 keeps `1/2` together, but in a URL a break may also follow a slash before a digit. A URL starts at `://` and ends at white space or a zero width space. A small kana starts no line, which is the default of rule LB1.

A returned end can fall inside a grapheme cluster, for example between a space and a combining mark. Combine the ends with grapheme boundaries before showing them.

`linebreak.class(cp)` returns the `Line_Break` property after rule LB1. It keeps `.SA` for the letters `words` knows, and it splits QU and AL where a rule does. It never returns `.edge`.

```zig
var iterator: text.linebreak.Iterator(.{ .words = false }) = .init("well-known");
try std.testing.expectEqual(@as(?usize, 5), iterator.next());
```

## Break between words without spaces

UAX #14 leaves the words of Thai, Lao, Khmer, and Burmese to other means. A linear model over the letters around a place finds word starts in those languages.

`Iterator(.{ .words = true })` uses the model. `linebreak.words.Place.at(text, index)` returns a `linebreak.words.Place` when the letters around `index` form a candidate break, or null. It also returns null at the first letter of a run. A word does start there, but no letter is before it. `Place.startsWord()` computes the answer. `Place.language` and `Place.window` describe the model inputs, and `Place.reach` is the offset past which the answer does not depend on the text.

The weights live in `src/linebreak/words.bin` and add 64 KiB to a program. Only code that uses `linebreak.words` or `Iterator(.{ .words = true })` contains them. `Iterator(.{ .words = false })` does not pay for them.

With `.words = false`, text in these languages breaks only at spaces, punctuation, and zero width spaces. `linebreak.words` does not depend on this option. It answers for one place, such as a cursor.

`tools/words.py` names the training sources and checks their hashes, and `tools/train.zig` fits the table again. `THIRD_PARTY.md` lists the licenses.

```zig
const thai = "ภาษาไทยไม่มีช่องว่างคำ";
var words: text.linebreak.Iterator(.{ .words = true }) = .init(thai);
var start: usize = 0;
for ([_][]const u8{ "ภาษา", "ไทย", "ไม่มี", "ช่อง", "ว่าง", "คำ" }) |word| {
    const end = words.next() orelse return error.TooFewWords;
    try std.testing.expectEqualStrings(word, thai[start..end]);
    start = end;
}
try std.testing.expectEqual(@as(?usize, null), words.next());
```

# Bidirectional text

`bidi` implements UAX #9 for one paragraph. It allocates nothing. The caller supplies every buffer, as long as the input, and can use the buffers again. Resolution and reordering take time linear in the input.

## Resolve one paragraph

`bidi.resolve(input, direction, scratch, levels)` resolves one paragraph of `[]const u21`. `scratch` is a `[]bidi.Scratch` as long as `input`, and `levels` is a `[]u8` as long as `input`. The return value is the paragraph level, 0 for left-to-right or 1 for right-to-left.

`bidi.Direction` is `.auto` to apply rules P2 and P3 from the first strong character, `.ltr` for level 0, or `.rtl` for level 1.

Splitting text into paragraphs is rule P1 and is up to the caller. `bidi.resolve` takes one paragraph, so put a paragraph separator at the end of `input` if it has one.

Code points that rule X9 removes get the level of the text before them, so they do not divide a run. `bidi.isRemoved(cp)` names those code points. `bidi.paragraphLevel(input)` applies rules P2 and P3 without resolving the paragraph, and `bidi.class(cp)` returns the `Bidi_Class` property.

## Reorder a line

After the caller breaks a paragraph into lines, `bidi.reorder(line, paragraph_level, levels, order)` applies rules L1 and L2 to one line. `line` is the part of the paragraph on the line, `levels` is the same part of the levels that `resolve` produced, and `order` is a `[]usize` where the visual order is written left to right as indexes into `line`. All three have the same length.

L1 sets the level of white space at the end of the line and before separators to `paragraph_level`, so `reorder` changes `levels`. Copy the levels first if the line may end elsewhere.

`order` contains every code point of the line, including the ones that `isRemoved` names. Skip those when you draw the line.

## Mirror glyphs

Rules L3 (combining marks) and L4 (mirrored glyphs) belong to rendering. `bidi.isMirrored(cp)` is the Bidi_Mirrored property, and `bidi.mirror(cp)` returns the mirrored glyph, or null when `BidiMirroring.txt` names none. A renderer mirrors a glyph when `isMirrored(cp)` is true and the resolved direction is right-to-left.

```zig
const input = [_]u21{ 0x05D0, 0x05D1 };
var scratch: [input.len]text.bidi.Scratch = undefined;
var levels: [input.len]u8 = undefined;
var order: [input.len]usize = undefined;
const level = text.bidi.resolve(&input, .auto, &scratch, &levels);
try std.testing.expectEqual(@as(u8, 1), level);
text.bidi.reorder(&input, level, &levels, &order);
try std.testing.expectEqualSlices(usize, &.{ 1, 0 }, &order);
```

# Limits

text leaves out the following properties, algorithms, and rendering steps.

- Locale-specific case rules. The Turkish, Azeri, and Lithuanian conditions in `SpecialCasing.txt` are not applied. Casing is the root locale, so `unicode.lower` maps `I` to `i`.
- Character names, numeric values, East Asian width, and terminal width (`wcwidth`) have no symbol.
- `Script_Extensions` (`scx`) is not exposed. `unicode.script` returns the single Script property.
- Word-aware title casing is not implemented. `unicode.title` maps each code point.
- Normalization works on code points and returns an allocated result. It has no streaming form and no in-place form. `normalize.isNormalized` normalizes and compares; it has no quick-check path.
- `segment.graphemes` takes valid UTF-8 and does not validate it. `segment.words` and `segment.sentences` take code points. The package has no UTF-8 codec or transcoder; `std.unicode` supplies the codec.
- `linebreak.Iterator` finds line break opportunities from UAX #14 and does not hyphenate. Without `linebreak.Options.words = true`, Thai, Lao, Khmer, and Burmese break only at spaces, punctuation, and zero width spaces. `linebreak.words` covers those four languages only.
- Bidi resolution covers one paragraph. Splitting at rule P1 is up to the caller. Rules L3 (combining marks) and L4 (mirrored glyphs) belong to rendering; `bidi.isMirrored` and `bidi.mirror` provide the L4 data, and the package draws no glyphs or Arabic joining forms.
