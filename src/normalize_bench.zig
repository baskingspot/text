//! The normalize module's benchmarks: the four normalization forms over mixed
//! text with composites, Hangul, and compatibility mappings, English and French
//! text, and plain ASCII.

const std = @import("std");
const Allocator = std.mem.Allocator;

const testingx = @import("testingx");
const normalize = @import("text").normalize;

const input = @import("bench_input.zig");

fn nfc(gpa: Allocator, code_points: []const u21) ![]u21 {
    return normalize.normalize(gpa, .nfc, code_points);
}

fn nfd(gpa: Allocator, code_points: []const u21) ![]u21 {
    return normalize.normalize(gpa, .nfd, code_points);
}

fn nfkc(gpa: Allocator, code_points: []const u21) ![]u21 {
    return normalize.normalize(gpa, .nfkc, code_points);
}

fn nfkd(gpa: Allocator, code_points: []const u21) ![]u21 {
    return normalize.normalize(gpa, .nfkd, code_points);
}

pub fn benchmarkNormalizeNfc(b: *testingx.B) !void {
    try input.mapping(nfc, input.normalization_input, b);
}

pub fn benchmarkNormalizeNfd(b: *testingx.B) !void {
    try input.mapping(nfd, input.normalization_input, b);
}

pub fn benchmarkNormalizeNfkc(b: *testingx.B) !void {
    try input.mapping(nfkc, input.normalization_input, b);
}

pub fn benchmarkNormalizeNfkd(b: *testingx.B) !void {
    try input.mapping(nfkd, input.normalization_input, b);
}

// English and French take the ASCII and Latin-1 fast paths. The mixed rows are
// the non-ASCII controls that keep the tables busy.
pub fn benchmarkNormalizeNfcEnglish(b: *testingx.B) !void {
    try input.mapping(nfc, input.ascii, b);
}

pub fn benchmarkNormalizeNfkcEnglish(b: *testingx.B) !void {
    try input.mapping(nfkc, input.ascii, b);
}

pub fn benchmarkNormalizeNfcFrench(b: *testingx.B) !void {
    try input.mapping(nfc, input.french, b);
}

pub fn benchmarkNormalizeNfkcFrench(b: *testingx.B) !void {
    try input.mapping(nfkc, input.french, b);
}
