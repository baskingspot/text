//! The bidi module's benchmarks: level resolution and reordering over a mixed
//! bidirectional paragraph and over plain ASCII.

const testingx = @import("testingx");

const input = @import("bench_input.zig");

pub fn benchmarkBidiResolve(b: *testingx.B) !void {
    try input.resolve(input.bidi_text, b);
}

pub fn benchmarkBidiAsciiResolve(b: *testingx.B) !void {
    try input.resolve(input.ascii_line, b);
}
