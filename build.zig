const std = @import("std");
const Build = std.Build;

const test_files = [_][]const u8{
    "auxiliary/GraphemeBreakTest.txt",
    "auxiliary/WordBreakTest.txt",
    "auxiliary/SentenceBreakTest.txt",
    "auxiliary/LineBreakTest.txt",
    "NormalizationTest.txt",
    "BidiTest.txt",
    "BidiCharacterTest.txt",
};

/// What `test/ucd.zig` compares the package with.
const data_files = [_][]const u8{
    "BidiBrackets.txt",
    "BidiMirroring.txt",
    "Blocks.txt",
    "CaseFolding.txt",
    "CompositionExclusions.txt",
    "DerivedCoreProperties.txt",
    "EastAsianWidth.txt",
    "LineBreak.txt",
    "NormalizationTest.txt",
    "PropList.txt",
    "PropertyValueAliases.txt",
    "Scripts.txt",
    "SpecialCasing.txt",
    "UnicodeData.txt",
    "VerticalOrientation.txt",
    "auxiliary/GraphemeBreakProperty.txt",
    "auxiliary/SentenceBreakProperty.txt",
    "auxiliary/WordBreakProperty.txt",
    "emoji/emoji-data.txt",
    "extracted/DerivedBidiClass.txt",
    "extracted/DerivedJoiningType.txt",
};

pub fn build(b: *Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // An option, not only a step: asking for a lazy dependency fetches it, no
    // matter which step runs. Registered before the early return for testingx
    // so the first configure pass knows it.
    const want_ucd = b.option(
        bool,
        "ucd",
        "Fetch the UCD and add the steps that need it: conformance and regen",
    ) orelse false;

    // The one exported module. `src/tables.zig` is generated and committed,
    // so a consumer's build graph stops here.
    const mod = b.addModule("text", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    if (b.pkg_hash.len != 0) return;

    // testingx provides the test runner and the benchmark harness. It is lazy
    // because only the root build uses it.
    const testingx = b.dependencyLazy("testingx", .{ .target = target }) catch return;
    const runner: Build.Step.Compile.TestRunner = .{
        .path = testingx.path("src/runner.zig"),
        .mode = .simple,
    };

    const test_step = b.step("test", "Run the tests");

    const mod_tests = b.addTest(.{ .root_module = mod, .test_runner = runner });
    test_step.dependOn(&b.addRunArtifact(mod_tests).step);

    const gen_exe = b.addExecutable(.{
        .name = "gen",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/gen.zig"),
            .target = b.graph.host,
            .imports = &.{.{
                .name = "table",
                .module = b.createModule(.{
                    .root_source_file = b.path("src/table.zig"),
                    .target = b.graph.host,
                }),
            }},
        }),
    });
    const gen_tests = b.addTest(.{ .root_module = gen_exe.root_module, .test_runner = runner });
    test_step.dependOn(&b.addRunArtifact(gen_tests).step);

    const api_tests = addTests(b, "test/root.zig", mod, runner);
    for (test_files) |file| {
        const name = std.Io.Dir.path.basename(file);
        api_tests.root_module.addAnonymousImport(name, .{
            .root_source_file = b.path(b.fmt("test/data/{s}", .{name})),
        });
    }
    test_step.dependOn(&b.addRunArtifact(api_tests).step);

    // The guide's examples in docs/examples/root.zig run with the suite.
    const example_tests = addTests(b, "docs/examples/root.zig", mod, runner);
    test_step.dependOn(&b.addRunArtifact(example_tests).step);

    const train = b.addRunArtifact(b.addExecutable(.{
        .name = "train",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/train.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "text", .module = mod }},
        }),
    }));
    train.addPassthruArgs();
    const train_step = b.step("train", "Fit src/linebreak/words.bin to text from tools/words.py");
    train_step.dependOn(&train.step);

    // The benchmarks need their own optimized copy of the module: Zig keeps
    // each module's mode, and `mod` is Debug unless `-Doptimize` says not.
    // The bench module is always `.fast`, whatever `-Doptimize` says.
    if (b.lazyImport(@This(), "testingx")) |testingx_build| {
        const bench_mod = b.createModule(.{
            .root_source_file = b.path("src/root.zig"),
            .target = target,
            .optimize = .fast,
        });
        const run_bench = testingx_build.addBench(b, .{
            .module = testingx.module("testingx"),
            .root_source_file = b.path("src/bench.zig"),
            .imports = &.{.{ .name = "text", .module = bench_mod }},
            .target = target,
        });
        run_bench.addPassthruArgs();
        const bench_step = b.step("bench", "Run benchmarks (fast by default)");
        bench_step.dependOn(&run_bench.step);
    }

    if (!want_ucd) return;
    const ucd = b.dependencyLazy("ucd", .{}) catch return;

    const conformance_step = b.step(
        "conformance",
        "Run the complete UCD test files, and compare every property with the UCD",
    );
    const suites = [_]struct { []const u8, []const []const u8 }{
        .{ "test/conformance.zig", &test_files },
        .{ "test/ucd.zig", &data_files },
    };
    for (suites) |suite| {
        const root, const files = suite;
        const tests = addTests(b, root, mod, runner);
        for (files) |file| {
            tests.root_module.addAnonymousImport(std.Io.Dir.path.basename(file), .{
                .root_source_file = ucd.path(file),
            });
        }
        conformance_step.dependOn(&b.addRunArtifact(tests).step);
    }

    const gen = b.addRunArtifact(gen_exe);
    gen.setCwd(b.path("."));
    gen.addDirectoryArg(ucd.path("."));
    gen.addArg("src/tables.zig");
    const format = b.addSystemCommand(&.{ b.graph.zig_exe, "fmt", "src/tables.zig" });
    format.step.dependOn(&gen.step);

    const excerpt = b.addRunArtifact(b.addExecutable(.{
        .name = "excerpt",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/excerpt.zig"),
            .target = b.graph.host,
        }),
    }));
    excerpt.setCwd(b.path("."));
    excerpt.addDirectoryArg(ucd.path("."));
    excerpt.addArg("test/data");

    const regen = b.step("regen", "Rebuild src/tables.zig and test/data from the pinned UCD");
    regen.dependOn(&format.step);
    regen.dependOn(&excerpt.step);
}

/// Tests that import the package as its users do. The caller adds the files
/// they embed.
fn addTests(
    b: *Build,
    root: []const u8,
    mod: *Build.Module,
    runner: Build.Step.Compile.TestRunner,
) *Build.Step.Compile {
    return b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path(root),
            .target = mod.resolved_target,
            .imports = &.{.{ .name = "text", .module = mod }},
        }),
        .test_runner = runner,
    });
}
