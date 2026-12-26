//! Benchmarks for text. Run with `just bench` (fast).
//!
//! Property lookups run over a deterministic sample of code points from the
//! whole range. The algorithms run over a text in mixed scripts and over plain
//! ASCII, both compiled into this file.
//!
//! Output is the testingx benchmark format, so `benchstat` compares runs.

const std = @import("std");

const testingx = @import("testingx");
const text = @import("text");
const bidi = text.bidi;
const linebreak = text.linebreak;
const normalize = text.normalize;
const segment = text.segment;
const unicode = text.unicode;

pub fn benchmarkMain(b: *testingx.B) !void {
    try b.add("Unicode/Category", lookups(.{unicode.category}));
    try b.add("Unicode/Script", lookups(.{unicode.script}));
    try b.add("Unicode/Block", lookups(.{unicode.block}));
    try b.add("Unicode/ToUpper", lookups(.{unicode.toUpper}));
    try b.add("Unicode/Combined", lookups(.{
        unicode.category, unicode.script, unicode.block, unicode.toUpper,
    }));

    try b.add("Segment/Graphemes", graphemes(mixed));
    try b.add("Segment/Words", segments(segment.words, mixed));
    try b.add("Segment/Sentences", segments(segment.sentences, mixed));
    try b.add("LineBreak/Rules", lineBreaks(.{ .words = false }, mixed));
    try b.add("LineBreak/Words", lineBreaks(.{ .words = true }, repeat(thai_line)));
    try b.add("Normalize/NFC", mapping(nfc, mixed ++ normalization_text));
    try b.add("Normalize/NFD", mapping(nfd, mixed ++ normalization_text));
    try b.add("Normalize/NFKC", mapping(nfkc, mixed ++ normalization_text));
    try b.add("Case/Upper", mapping(unicode.upper, case_text));
    try b.add("Case/Lower", mapping(unicode.lower, case_text));
    try b.add("Case/Fold", mapping(unicode.fold, case_text));
    try b.add("Bidi/Resolve", resolve(bidi_text));

    try b.add("ASCII/Graphemes", graphemes(ascii));
    try b.add("ASCII/Words", segments(segment.words, ascii));
    try b.add("ASCII/Sentences", segments(segment.sentences, ascii));
    try b.add("ASCII/LineBreak", lineBreaks(.{ .words = false }, ascii));
    try b.add("ASCII/NFC", mapping(nfc, ascii));
    try b.add("ASCII/Upper", mapping(unicode.upper, ascii));
    try b.add("ASCII/Bidi", resolve(ascii_line));
}

const samples_len = 64 * 1024;

const mixed = repeat(mixed_utf8);
const ascii = repeat(ascii_line);

fn repeat(comptime line: []const u8) []const u8 {
    const lines: [256][line.len]u8 = comptime @splat(line[0..line.len].*);
    return comptime @ptrCast(&lines);
}

const mixed_utf8 =
    "The quick brown fox jumps over the lazy dog. 0123456789\n" ++
    "Grüße, façade, naïve, coöperate.\n" ++
    "Σίσυφος ἔπεα, Ἀθῆναι, ΐ.\n" ++
    "Кириллица, ёжик, Щука.\n" ++
    "مرحبا بالعالم، العربية.\n" ++
    "שלום עולם, עברית.\n" ++
    "क्षत्रिय, कर्म, हिन्दी.\n" ++
    "한글, 조선어, 서울.\n" ++
    "漢字, 日本語, 中文.\n" ++
    "👩🏽‍🚀🇨🇭👨🏻‍🍼🏳️‍🌈\n";

const ascii_line =
    "The quick brown fox (jumps) over the lazy dog. It can't be 3.14, she said.\n";

const thai_line =
    "ภาษาไทยไม่มีช่องว่างระหว่างคำ\n";

const normalization_text =
    "A\u{030A} \u{00C5} café naïve ﬁ ǆ ẛ ﬃ \u{212B} \u{1E0A} \u{1E0C}" ++
    " \u{AC01} \u{D55C} \u{1100}\u{1161}\u{11A8}" ++
    " \u{03D3} \u{03D4} \u{1F82} \u{FDFA}";

const case_text = "Straße GROSSẞ İIıi Σίσυφος ОН она ǅ ǆ Ǆ";

const bidi_text =
    "Hello עולם, هذا نص عربي، and a little more English. " ++
    "אבגד (efgh) [ijkl] مرحبا 1234. " ++
    "👩🏽‍🚀 mixed with 👨🏻‍🍼 and more.";

fn sampleCodePoints(allocator: std.mem.Allocator) ![]u21 {
    const code_points = try allocator.alloc(u21, samples_len);
    var index: usize = 0;
    var cp: u21 = 0;
    while (index < code_points.len) : (index += 1) {
        code_points[index] = cp;
        cp = @intCast((@as(u32, cp) + 0x9E37) % 0x110000);
    }
    return code_points;
}

fn decode(allocator: std.mem.Allocator, bytes: []const u8) ![]u21 {
    var out: std.ArrayList(u21) = .empty;
    errdefer out.deinit(allocator);
    var iterator: std.unicode.Utf8Iterator = .{ .bytes = bytes, .i = 0 };
    while (iterator.nextCodepoint()) |cp| {
        try out.append(allocator, cp);
    }
    return out.toOwnedSlice(allocator);
}

/// Look up every property of `properties` for each sampled code point.
fn lookups(comptime properties: anytype) testingx.Function {
    return struct {
        fn run(b: *testingx.B) !void {
            const code_points = try sampleCodePoints(b.allocator);
            defer b.allocator.free(code_points);
            b.setBytes(@intCast(code_points.len * @sizeOf(u21)));

            var sink: usize = 0;
            defer b.keepAlive(sink);
            while (try b.loop()) {
                for (code_points) |cp| {
                    inline for (properties) |property| {
                        const value = property(cp);
                        sink +%= if (@TypeOf(value) == u21) value else @backingInt(value);
                    }
                }
            }
        }
    }.run;
}

/// Iterate over the segments of `utf8`.
fn segments(comptime iterate: anytype, comptime utf8: []const u8) testingx.Function {
    return struct {
        fn run(b: *testingx.B) !void {
            const code_points = try decode(b.allocator, utf8);
            defer b.allocator.free(code_points);
            b.setBytes(utf8.len);

            var sink: usize = 0;
            defer b.keepAlive(sink);
            while (try b.loop()) {
                var iterator = iterate(code_points);
                while (iterator.next()) |part| sink +%= part.len;
            }
        }
    }.run;
}

/// Iterate over the grapheme clusters of `utf8`.
fn graphemes(comptime utf8: []const u8) testingx.Function {
    return struct {
        fn run(b: *testingx.B) !void {
            b.setBytes(utf8.len);
            var sink: usize = 0;
            defer b.keepAlive(sink);
            while (try b.loop()) {
                var iterator = segment.graphemes(utf8);
                while (iterator.next()) |cluster| sink +%= cluster.len;
            }
        }
    }.run;
}

/// Find every place where a line of `utf8` may wrap.
fn lineBreaks(
    comptime options: linebreak.Options,
    comptime utf8: []const u8,
) testingx.Function {
    return struct {
        fn run(b: *testingx.B) !void {
            b.setBytes(utf8.len);
            var sink: usize = 0;
            defer b.keepAlive(sink);
            while (try b.loop()) {
                var iterator: linebreak.Iterator(options) = .init(utf8);
                while (iterator.next()) |end| sink +%= end;
            }
        }
    }.run;
}

/// Map `utf8` to a new string.
fn mapping(comptime map: anytype, comptime utf8: []const u8) testingx.Function {
    return struct {
        fn run(b: *testingx.B) !void {
            const code_points = try decode(b.allocator, utf8);
            defer b.allocator.free(code_points);
            b.setBytes(@intCast(code_points.len * @sizeOf(u21)));

            var sink: usize = 0;
            defer b.keepAlive(sink);
            while (try b.loop()) {
                const mapped = try map(b.allocator, code_points);
                defer b.allocator.free(mapped);
                sink +%= mapped.len;
            }
        }
    }.run;
}

fn nfc(allocator: std.mem.Allocator, input: []const u21) ![]u21 {
    return normalize.normalize(allocator, .nfc, input);
}

fn nfd(allocator: std.mem.Allocator, input: []const u21) ![]u21 {
    return normalize.normalize(allocator, .nfd, input);
}

fn nfkc(allocator: std.mem.Allocator, input: []const u21) ![]u21 {
    return normalize.normalize(allocator, .nfkc, input);
}

/// Resolve `utf8` as one paragraph.
fn resolve(comptime utf8: []const u8) testingx.Function {
    return struct {
        fn run(b: *testingx.B) !void {
            const code_points = try decode(b.allocator, utf8);
            defer b.allocator.free(code_points);
            b.setBytes(@intCast(code_points.len * @sizeOf(u21)));

            const scratch = try b.allocator.alloc(bidi.Scratch, code_points.len);
            defer b.allocator.free(scratch);
            const levels = try b.allocator.alloc(u8, code_points.len);
            defer b.allocator.free(levels);
            const order = try b.allocator.alloc(usize, code_points.len);
            defer b.allocator.free(order);

            var sink: usize = 0;
            defer b.keepAlive(sink);
            while (try b.loop()) {
                const paragraph_level = bidi.resolve(code_points, .auto, scratch, levels);
                bidi.reorder(code_points, paragraph_level, levels, order);
                sink +%= order[0];
            }
        }
    }.run;
}
