# text: Unicode character data in Zig, generated from the Unicode Character Database. `just --list` shows the recipes.
# AGENTS.md holds the working conventions.

[private]
default:
    @just --list

[doc("The tests, with excerpts of the UCD test files. Built by bs")]
[group("test")]
test:
    bs build test --summary all

[doc("Fetch the pinned UCD and run its complete test files. Built by bs")]
[group("test")]
conformance:
    bs build conformance -Ducd --summary all

[doc("Everything test and conformance run, built by zig, so a bs bug cannot hide one of ours")]
[group("test")]
test-zig:
    zig build test conformance -Ducd --summary all

[doc("Run the benchmarks (fast by default); args pass to the binary: just bench --benchtime=250ms --filter=Unicode")]
[group("bench")]
bench *ARGS:
    zig build bench -- {{ ARGS }}

[doc("Run every benchmark once: proves the suite builds and runs, without measuring")]
[group("bench")]
bench-smoke:
    zig build bench -- --benchtime=8x --count=1 --no-env

[doc("Fetch the pinned UCD and rebuild src/tables.zig and test/data. Commit the result")]
[group("data")]
regen:
    bs build regen -Ducd

[doc("Lint Zig, Nix, Markdown, the workflows, and this justfile: ziglint, ziglint fmt, nix fmt, oxfmt, actionlint, zizmor, and just --fmt")]
[group("lint")]
lint:
    ziglint
    baskingspot-lint src
    ziglint fmt --check src test tools build.zig build.zig.zon
    nix fmt -- --ci
    oxfmt --check README.md AGENTS.md CHANGELOG.md THIRD_PARTY.md .github .oxfmtrc.jsonc
    actionlint
    zizmor .
    just --fmt --check

[doc("Format everything lint checks")]
[group("lint")]
fmt:
    ziglint fmt src test tools build.zig build.zig.zon
    nix fmt
    oxfmt README.md AGENTS.md CHANGELOG.md THIRD_PARTY.md .github .oxfmtrc.jsonc
    just --fmt

[doc("Everything CI runs: the tests, benchmark smoke, lint, and conformance, then the tests again with zig")]
[group("ci")]
ci: test bench-smoke lint conformance test-zig
