# Changelog

All notable changes to text are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [0.1.0] - 2026-12-30

### Added

- `just bench` runs the testingx benchmark suite in `src/bench.zig`, and `just bench-smoke` runs every row once.

- `unicode` holds the general categories, the UAX #31 `ID_Start` and `ID_Continue` predicates with their NFKC-closed `XID` forms, the `White_Space` property, and the simple `toUpper`, `toLower`, and `toTitle` mappings.
- `unicode.script` and `unicode.block` answer the Script and Block properties, and `unicode.scriptCode` gives the ISO 15924 code of a script.
- `unicode.toUpperFull`, `toLowerFull`, and `toTitleFull` expand to up to three code points. `unicode.upper`, `lower`, and `title` map a string; `lower` applies the Final_Sigma rule. `unicode.fold` and `foldSimple` are case folding.
- `unicode.joiningType` answers the Joining_Type property, which decides the forms of Arabic letters.
- `unicode.verticalOrientation` answers the Vertical_Orientation property of UAX #50: which characters stand upright in vertical text, which are rotated, and which take the vertical form of the font.
- `normalize.composePair` and `normalize.decomposePair` compose two code points and split a composite, without an allocator. `normalize.isCompositionExcluded` names the code points that NFC never keeps.
- `normalize.decomposeStep` gives one step of the canonical decomposition of a code point, also for those that NFC never keeps. It needs neither an allocator nor the compatibility data.
- `normalize.normalize` and `normalize.isNormalized` implement NFC, NFD, NFKC, and NFKD from UAX #15.
- `segment.graphemes`, `words`, and `sentences` implement the UAX #29 boundaries, with `isGraphemeBoundary`, `isWordBoundary`, and `isSentenceBoundary` for one position. Graphemes take valid UTF-8 and byte offsets; words and sentences take code points.
- `bidi.resolve` gives the UAX #9 levels of one paragraph, and `bidi.reorder` the visual order of each of its lines. Neither allocates: the caller supplies the buffers. The order includes the characters that rule X9 removes, which `bidi.isRemoved` names. `bidi.mirror` exposes the data rule L4 needs.
- `unicode.version` names the Unicode release the tables come from, 18.0.0.
- `segment.nextGraphemeBoundary`, `previousGraphemeBoundary`, `graphemeEnd`, and `graphemeStart` find the cluster boundaries around a byte offset. `segment.repairGraphemes` finds how much of the text after an edit joins the cluster before it, and `segment.isEmoji` tells whether to show a cluster as an emoji.
- `segment.Graphemes`, `segment.Words`, and `segment.Sentences` name their constructor, `init(input)`, and require every field.
- `linebreak.Iterator` finds where a line may wrap, from UAX #14. With `.words = true` it also breaks between the words of Thai, Lao, Khmer, and Burmese, and `linebreak.words` answers that for one place.
