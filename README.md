# text

Unicode character data and algorithms in Zig, generated from the Unicode
Character Database.

`std.unicode` has the codecs and no character tables. This package answers what
a code point is, how text is normalized, where graphemes, words, and sentences
end, where a line may wrap, and how a bidirectional paragraph resolves. Every answer comes from the
Unicode Character Database at the release named by `unicode.version`, generated
by `tools/gen.zig` and checked in.

```zig
const text = @import("text");

if (!text.unicode.isXidStart(cp)) return error.NotAnIdentifier;
const upper = text.unicode.toUpper(cp);
const composed = try text.normalize.normalize(allocator, .nfc, code_points);
```

This project is incubating. Its API will change, and it is not ready to depend
on.

## What is in it

- `unicode.category` returns the general category as a `Category`, from `Lu` to `Cn`. The group predicates `isLetter`, `isMark`, `isNumber`, `isPunctuation`, `isSymbol`, `isSeparator`, and `isOther` are that answer checked against a set.
- `unicode.isIdStart` and `unicode.isIdContinue` are UAX #31 identifiers. The `xid` forms are the NFKC-closed versions. `_` and `$` are not ID_Start; a language that allows them adds that rule.
- `unicode.isWhiteSpace` is the White_Space property. `unicode.script` and `unicode.block` answer the Script and Block properties, and `unicode.scriptCode` gives the ISO 15924 code of a script, such as `Latn`. `unicode.joiningType` is the Joining_Type property, and `unicode.verticalOrientation` tells which characters stand upright in vertical text, from UAX #50.
- `unicode.toUpper`, `toLower`, and `toTitle` are the simple one-to-one case mappings. The `Full` forms expand to up to three code points, `unicode.upper` and `unicode.lower` map a string, and `unicode.fold` is full case folding. `lower` applies the Final_Sigma rule.
- `normalize.normalize` implements NFC, NFD, NFKC, and NFKD from UAX #15, and `normalize.isNormalized` checks a string. `normalize.composePair` and `decomposePair` do one step of NFC and its reverse, without an allocator. `isCompositionExcluded` names the code points that NFC never keeps, and `decomposeStep` splits those too.
- `segment.graphemes`, `segment.words`, and `segment.sentences` implement the UAX #29 boundaries, and the `is…Boundary` predicates answer one position. Graphemes take valid UTF-8 and byte offsets. Words and sentences take code points.
- `segment.nextGraphemeBoundary` and `previousGraphemeBoundary` move a cursor, `segment.repairGraphemes` finds how far an edit changes the clusters after it, and `segment.isEmoji` tells whether to show a cluster as an emoji.
- `linebreak.Iterator` implements UAX #14 over UTF-8. `Iterator(.{ .words = true })` also breaks between the words of Thai, Lao, Khmer, and Burmese, which have no spaces between them. It adds 64 KiB of weights to your program; `.words = false` does not.
- `linebreak.words` answers whether a word of those languages starts at one place, for moving a cursor or selecting a word.
- `bidi.resolve` and `bidi.reorder` implement UAX #9: `resolve` gives the levels of one paragraph, and `reorder` the visual order of each line after you wrap it. They allocate nothing. You supply the buffers, as long as the text, and can use them again. `bidi.mirror` exposes the glyph mapping that rule L4 needs.

Not implemented:

- Locale-specific case rules: the Turkish, Azeri, and Lithuanian conditions in `SpecialCasing.txt` are not applied. Casing is the root locale, so `lower('I')` is `i`.
- `unicode.title` maps each code point. Word-aware title casing belongs to the caller.
- `Script_Extensions` (`scx`). `unicode.script` is the single Script property.
- Rules L3 and L4 of the bidi algorithm are rendering. `bidi.mirror` carries the data, but this package does not draw glyphs.
- Paragraph splitting for bidi: `bidi.resolve` takes one paragraph. Split at `B` first.

## Install

```sh
zig fetch --save git+https://github.com/baskingspot/text
```

Add the module in `build.zig`:

```zig
const text = b.dependency("text", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("text", text.module("text"));
```

`text` builds with Zig 0.17 only.

## Work on it

```sh
just ci
```

Direnv loads the dev shell. `just` lists the recipes, and `just ci` runs what CI runs: the tests, lint, and the conformance suites. `just regen` fetches the UCD release pinned in `build.zig.zon` and rebuilds `src/tables.zig` and `test/data`; commit the result. `just test` runs excerpts of the UCD test files, and `just conformance` fetches the release and runs the complete files. `just bench` runs the local benchmarks with testingx; the numbers are not claims.

The generator is `tools/gen.zig`. It reads the UCD release that the `ucd` dependency pins and writes every table to `src/tables.zig`; `tools/excerpt.zig` cuts `test/data` from the same release. Neither runs in a consumer's build.

The weights in `src/linebreak/words.bin` come from other sources. `tools/words.py` names them and checks their hashes, and `zig build train` fits the weights again.

## License

MIT. See [`LICENSE`](LICENSE). The Unicode data is under the Unicode License V3; [`LICENSE-UNICODE`](LICENSE-UNICODE) reproduces it and [`THIRD_PARTY.md`](THIRD_PARTY.md) names the files. The weights in `src/linebreak/words.bin` come from works under the licenses in [`LICENSE-WORDS`](LICENSE-WORDS).

## How it's made

Built with LLM assistance. [How, in detail](https://github.com/baskingspot/.github/blob/main/docs/AI.md).

<a href="https://github.com/baskingspot"><img src="https://raw.githubusercontent.com/baskingspot/.github/main/brand/assets/badge.svg" alt="baskingspot" height="24"></a>
