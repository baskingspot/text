# text: Unicode character data in Zig, generated from the Unicode Character Database. `just --list` shows the recipes.
# AGENTS.md holds the working conventions.

markdown := "README.md AGENTS.md CHANGELOG.md THIRD_PARTY.md docs/content docs/config.toml .github .oxfmtrc.jsonc"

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

[doc("Lint Zig, Nix, Markdown, the workflows, and this justfile: ziglint, baskingspot-lint, ziglint fmt, nix fmt, oxfmt, actionlint, zizmor, and just --fmt")]
[group("lint")]
lint:
    ziglint
    baskingspot-lint src docs/examples
    ziglint fmt --check src test tools docs/examples build.zig build.zig.zon
    nix fmt -- --ci
    oxfmt --check {{ markdown }}
    actionlint
    zizmor .
    just --fmt --check

[doc("Format everything lint checks")]
[group("lint")]
fmt:
    ziglint fmt src test tools docs/examples build.zig build.zig.zon
    nix fmt
    oxfmt {{ markdown }}
    just --fmt

[doc("Everything CI runs: the tests, benchmark smoke, lint, conformance, the tests again with zig, and the site build")]
[group("ci")]
ci: test bench-smoke lint conformance test-zig doc

[doc("Build the site into zig-out/site/text/: the guide (Zola, from docs/) and the API reference (docgen JSON, rendered by the theme's api.html) under api/. The router in baskingspot/site serves /text/... from it")]
[group("docs")]
doc: api
    baskingspot-docs build text

[doc("Edit the guide with live reload (http://127.0.0.1:1111), API reference included")]
[group("docs")]
guide: api
    baskingspot-docs serve text

# The API reference data. docgen comes from the baskingspot flake's docs shell,
# so this is not a Zig build dependency.
[private]
api:
    docgen --root src/root.zig --title text --repo-url https://github.com/baskingspot/text --rev main --format json --out docs/data

[doc("Deploy the rendered docs to Cloudflare as an assets-only Worker (config in wrangler.jsonc). Needs CLOUDFLARE_API_TOKEN in the environment, plus CLOUDFLARE_ACCOUNT_ID if the token can see more than one account")]
[group("docs")]
doc-deploy: doc
    wrangler deploy
