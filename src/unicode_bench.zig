//! The unicode module's benchmarks: property lookups over sampled code points
//! across the whole range, and case mapping over mixed text and plain ASCII.

const testingx = @import("testingx");
const unicode = @import("text").unicode;

const input = @import("bench_input.zig");

pub fn benchmarkUnicodeCategory(b: *testingx.B) !void {
    try input.lookups(.{unicode.category}, b);
}

pub fn benchmarkUnicodeScript(b: *testingx.B) !void {
    try input.lookups(.{unicode.script}, b);
}

pub fn benchmarkUnicodeBlock(b: *testingx.B) !void {
    try input.lookups(.{unicode.block}, b);
}

pub fn benchmarkUnicodeJoiningType(b: *testingx.B) !void {
    try input.lookups(.{unicode.joiningType}, b);
}

pub fn benchmarkUnicodeVerticalOrientation(b: *testingx.B) !void {
    try input.lookups(.{unicode.verticalOrientation}, b);
}

pub fn benchmarkUnicodeToUpper(b: *testingx.B) !void {
    try input.lookups(.{unicode.toUpper}, b);
}

pub fn benchmarkUnicodeCombined(b: *testingx.B) !void {
    try input.lookups(.{
        unicode.category, unicode.script, unicode.block, unicode.toUpper,
    }, b);
}

pub fn benchmarkUnicodeUpper(b: *testingx.B) !void {
    try input.mapping(unicode.upper, input.case_text, b);
}

pub fn benchmarkUnicodeLower(b: *testingx.B) !void {
    try input.mapping(unicode.lower, input.case_text, b);
}

pub fn benchmarkUnicodeFold(b: *testingx.B) !void {
    try input.mapping(unicode.fold, input.case_text, b);
}

pub fn benchmarkUnicodeFoldFullAscii(b: *testingx.B) !void {
    try input.foldCodePoints(input.fold_ascii, b);
}

pub fn benchmarkUnicodeFoldFullNonAscii(b: *testingx.B) !void {
    try input.foldCodePoints(input.fold_non_ascii, b);
}

pub fn benchmarkUnicodeAsciiUpper(b: *testingx.B) !void {
    try input.mapping(unicode.upper, input.ascii, b);
}
