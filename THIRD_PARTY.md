# Generated data

`src/tables.zig` is generated from the Unicode Character Database by
`tools/gen.zig`. It ships the derived data, not the UCD text. This file names
the source files, their license, and the release they came from.

## Unicode Character Database

- Release: 18.0.0
- Upstream: <https://www.unicode.org/Public/18.0.0/ucd/>
- License: Unicode License V3, reproduced in [`LICENSE-UNICODE`](LICENSE-UNICODE)

Files read by the generator:

- `UnicodeData.txt`
- `DerivedCoreProperties.txt`
- `PropList.txt`
- `Scripts.txt`
- `Blocks.txt`
- `SpecialCasing.txt`
- `CaseFolding.txt`
- `DerivedNormalizationProps.txt`
- `BidiBrackets.txt`
- `BidiMirroring.txt`
- `extracted/DerivedBidiClass.txt`
- `extracted/DerivedBinaryProperties.txt`
- `extracted/DerivedJoiningType.txt`
- `auxiliary/GraphemeBreakProperty.txt`
- `auxiliary/WordBreakProperty.txt`
- `auxiliary/SentenceBreakProperty.txt`
- `emoji/emoji-data.txt`
- `PropertyValueAliases.txt`
- `LineBreak.txt`
- `EastAsianWidth.txt`
- `VerticalOrientation.txt`

The generated table holds:

- The general category, canonical combining class, decomposition, and simple
  case mappings of each assigned code point, from `UnicodeData.txt`.
- `ID_Start`, `ID_Continue`, `XID_Start`, `XID_Continue`, `Cased`,
  `Case_Ignorable`, and `Indic_Conjunct_Break`, from
  `DerivedCoreProperties.txt`.
- `White_Space` and `Bidi_Mirrored`, from `PropList.txt` and
  `extracted/DerivedBinaryProperties.txt`.
- `Script`, from `Scripts.txt`, and `Block`, from `Blocks.txt`.
- The ISO 15924 code of each script, from `PropertyValueAliases.txt`.
- `Joining_Type`, from `extracted/DerivedJoiningType.txt`.
- The full case mappings, from `SpecialCasing.txt`, and the case folds, from
  `CaseFolding.txt`.
- Full composition exclusions from `DerivedNormalizationProps.txt`, and the
  decomposition sequences from `UnicodeData.txt`.
- `Grapheme_Cluster_Break`, `Word_Break`, and `Sentence_Break` from the
  `auxiliary` files, `Extended_Pictographic` and
  `Emoji_Presentation` from `emoji/emoji-data.txt`, and
  the paired brackets and mirrored glyphs from `BidiBrackets.txt` and
  `BidiMirroring.txt`.
- `Line_Break` after rule LB1, from `LineBreak.txt`, with the general categories,
  widths, and unassigned pictographs its rules read.
- `Vertical_Orientation`, from `VerticalOrientation.txt`.
- `Bidi_Class` from `extracted/DerivedBidiClass.txt`, including the `@missing`
  defaults for unassigned code points.

`test/data` holds the grapheme, word, and sentence break tests, and excerpts of
`LineBreakTest.txt`, `NormalizationTest.txt`, `BidiTest.txt`, and
`BidiCharacterTest.txt`, under the same license. The package
does not include them. No other UCD text is vendored. `just regen` fetches the release pinned
by the `ucd` dependency in `build.zig.zon`, verifies the archive hash, and runs
the generators. A consumer of the package fetches neither the data nor the
generator.

## Word weights

`src/linebreak/words.bin` holds the weights that `linebreak.words` uses. They are
fitted to the line breaks of ICU 76.1 in text from the Asian Language Treebank,
Common Voice, and the ICU dictionaries. `tools/words.py` names each file with its
SHA-256 sum, and [`LICENSE-WORDS`](LICENSE-WORDS) reproduces their licenses.

To fit them again, install ICU 76.1 and PyICU 2.17, put the files in one
directory, and run:

```sh
python3 tools/words.py "$sources" > words.txt
zig build train -Doptimize=safe -- words.txt 15 src/linebreak/words.bin
```

The number is the size: 2^15 weights for each language.
