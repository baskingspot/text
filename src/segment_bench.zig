//! The segment module's benchmarks: grapheme, word, and sentence boundaries
//! over mixed scripts and plain ASCII.

const testingx = @import("testingx");
const segment = @import("text").segment;

const input = @import("bench_input.zig");

pub fn benchmarkSegmentGraphemes(b: *testingx.B) !void {
    try input.graphemes(input.mixed, b);
}

pub fn benchmarkSegmentWords(b: *testingx.B) !void {
    try input.segments(segment.words, input.mixed, b);
}

pub fn benchmarkSegmentSentences(b: *testingx.B) !void {
    try input.segments(segment.sentences, input.mixed, b);
}

pub fn benchmarkSegmentAsciiGraphemes(b: *testingx.B) !void {
    try input.graphemes(input.ascii, b);
}

pub fn benchmarkSegmentAsciiWords(b: *testingx.B) !void {
    try input.segments(segment.words, input.ascii, b);
}

pub fn benchmarkSegmentAsciiSentences(b: *testingx.B) !void {
    try input.segments(segment.sentences, input.ascii, b);
}
