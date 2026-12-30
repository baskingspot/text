//! The bench suite: registers each area's contextual bench file. `addMod`
//! discovers the top-level `pub fn benchmark*` declarations, and the printed
//! rows carry the area through their names (`BenchmarkUnicodeCategory`,
//! `BenchmarkBidiResolve`).

const testingx = @import("testingx");

const bidi = @import("bidi_bench.zig");
const linebreak = @import("linebreak_bench.zig");
const normalize = @import("normalize_bench.zig");
const segment = @import("segment_bench.zig");
const unicode = @import("unicode_bench.zig");

pub fn benchmarkMain(b: *testingx.B) !void {
    try b.addMod(unicode);
    try b.addMod(normalize);
    try b.addMod(segment);
    try b.addMod(linebreak);
    try b.addMod(bidi);
}
