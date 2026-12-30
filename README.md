<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/static/logo-dark.svg">
    <img src="docs/static/logo.svg" alt="text" height="48">
  </picture>
</h1>

Unicode character data and algorithms in Zig, generated from the Unicode Character Database.

`std.unicode` has the UTF-8 codecs and no character tables. text answers what a code point is, how text is normalized, where graphemes, words, and sentences end, where a line may wrap, and how a bidirectional paragraph resolves. Every table comes from the Unicode Character Database at the release `unicode.version` names, except the word weights for Thai, Lao, Khmer, and Burmese. `tools/gen.zig` generates the tables, and they are checked in.

```zig
const text = @import("text");

if (!text.unicode.isXidStart(cp)) return error.NotAnIdentifier;
const upper = text.unicode.toUpper(cp);
const composed = try text.normalize.normalize(gpa, .nfc, code_points);
defer gpa.free(composed);
```

## What is in it

- [Character data](https://baskingspot.dev/text/#character-data): `unicode.category`, `unicode.isLetter`, `unicode.script`, `unicode.isIdStart`, `unicode.joiningType`, and `unicode.verticalOrientation` answer properties from the Unicode 18.0.0 tables.
- [Case mapping](https://baskingspot.dev/text/#case-mapping): `unicode.toUpper` and the `Full` forms map one code point, `unicode.lower` applies Final_Sigma, and `unicode.fold` folds a string to `[]u21`.
- [Normalization](https://baskingspot.dev/text/#normalization): `normalize.normalize` produces NFC, NFD, NFKC, and NFKD, and `composePair` and `decomposeStep` move one step without an allocator.
- [Segmentation](https://baskingspot.dev/text/#segmentation): `segment.graphemes` iterates UTF-8 clusters, `segment.words` and `segment.sentences` split code points, and `segment.isEmoji` decides how to draw a cluster.
- [Line breaking](https://baskingspot.dev/text/#line-breaking): `linebreak.Iterator` returns the end of each unbreakable piece over UTF-8, with optional `words` for Thai, Lao, Khmer, and Burmese.
- [Bidirectional text](https://baskingspot.dev/text/#bidirectional-text): `bidi.resolve` sets explicit and implicit levels for one paragraph and `bidi.reorder` orders each line, both into caller buffers.

Not implemented:

- Locale-specific case rules: the Turkish, Azeri, and Lithuanian conditions in `SpecialCasing.txt` are not applied, so `unicode.lower` maps `I` to `i`.
- Character names, numeric values, East Asian width, and `wcwidth` have no symbol.
- `Script_Extensions` (`scx`): `unicode.script` is the single Script property.
- Word-aware title casing: `unicode.title` maps each code point.
- `normalize.isNormalized` normalizes and compares; it allocates and has no quick-check path.
- UTF-8 validation and transcoding: `segment.graphemes` requires valid UTF-8, and the package has no codec.
- Hyphenation: `linebreak.Iterator` finds break opportunities only. Without `.words = true`, it does not break between the words of Thai, Lao, Khmer, and Burmese.
- Bidi rendering: `bidi.resolve` takes one paragraph, and rules L3 and L4 belong to rendering; `bidi.mirror` carries the L4 data.

## Install

```sh
zig fetch --save https://baskingspot.dev/text/v0.1.0.tar.gz
```

Add the module in `build.zig`:

```zig
const text = b.dependency("text", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("text", text.module("text"));
```

text builds with Zig 0.17 only.

## Documentation

- The [guide](https://baskingspot.dev/text/) covers character data, case mapping, normalization, segmentation, line breaking, bidirectional text, and the limits.
- The [API reference](https://baskingspot.dev/text/api/) documents every public symbol.
- [`docs/examples/`](docs/examples/) exercises the guide's examples. `just test` compiles and runs them with the module's own tests.

## Work on it

```sh
just ci
```

Direnv loads the dev shell from `.envrc`, which provides the toolchain and the site tools. `just` lists the recipes, and `just ci` runs what CI runs: the tests, lint, conformance, the tests again with zig, and the site build.

`just test` runs the unit tests, the guide examples, and excerpts of the UCD test files using bs. `just test-zig` runs the tests and the conformance suites with zig. `just conformance` fetches the UCD release pinned in `build.zig.zon` and runs the complete files. `just regen` fetches the release and rebuilds `src/tables.zig` and `test/data`; commit the result. `just bench` runs the benchmarks. CI runs each benchmark with `just bench-smoke`. `just guide` serves the guide with live reload, and `just doc` builds the site into `zig-out/site/text/`.

The generator is `tools/gen.zig`. It reads the UCD release that the `ucd` dependency pins and writes every table to `src/tables.zig`; `tools/excerpt.zig` cuts `test/data` from the same release. Neither runs in a consumer's build.

The weights in `src/linebreak/words.bin` come from other sources. `tools/words.py` names them and checks their hashes, and `zig build train` fits the weights again.

## License

MIT. See [`LICENSE`](LICENSE). The Unicode data is under the Unicode License V3; [`LICENSE-UNICODE`](LICENSE-UNICODE) reproduces it and [`THIRD_PARTY.md`](THIRD_PARTY.md) names the files. The weights in `src/linebreak/words.bin` come from works under the licenses in [`LICENSE-WORDS`](LICENSE-WORDS). The logo files in `docs/static/` are baskingspot marks and are not covered by the MIT license. See [`docs/static/LICENSE`](docs/static/LICENSE).

## How it's made

Built with LLM assistance. [How, in detail](https://github.com/baskingspot/.github/blob/main/docs/AI.md).

<a href="https://github.com/baskingspot"><img src="https://raw.githubusercontent.com/baskingspot/.github/main/brand/assets/badge.svg" alt="baskingspot" height="24"></a>
