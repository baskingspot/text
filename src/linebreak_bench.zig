//! The linebreak module's benchmarks: UAX #14 breaks over mixed scripts, the
//! word model over Thai text, and plain ASCII.

const testingx = @import("testingx");
const linebreak = @import("text").linebreak;

const input = @import("bench_input.zig");

pub fn benchmarkLineBreakRules(b: *testingx.B) !void {
    try input.lineBreaks(.{ .words = false }, input.mixed, b);
}

pub fn benchmarkLineBreakWords(b: *testingx.B) !void {
    try input.lineBreaks(.{ .words = true }, input.thai, b);
}

pub fn benchmarkLineBreakAsciiRules(b: *testingx.B) !void {
    try input.lineBreaks(.{ .words = false }, input.ascii, b);
}
