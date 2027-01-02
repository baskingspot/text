//! Shared fixtures and loops for the contextual benchmarks in `*_bench.zig`.

const std = @import("std");
const Allocator = std.mem.Allocator;
const unicode = std.unicode;

const testingx = @import("testingx");
const text = @import("text");
const bidi = text.bidi;
const linebreak = text.linebreak;
const segment = text.segment;

pub const samples_len = 64 * 1024;

pub const mixed = repeat(mixed_utf8);
pub const ascii = repeat(ascii_line);
pub const fold_ascii = repeat(fold_ascii_line);
pub const fold_non_ascii = repeat(fold_non_ascii_line);
pub const french = repeat(french_line);
pub const thai = repeat(thai_line);
pub const normalization_input = mixed ++ normalization_text;
pub const case_text = "Straße GROSSẞ İIıi Σίσυφος ОН она ǅ ǆ Ǆ";
pub const bidi_text =
    "Hello עולם, هذا نص عربي، and a little more English. " ++
    "אבגד (efgh) [ijkl] مرحبا 1234. " ++
    "👩🏽‍🚀 mixed with 👨🏻‍🍼 and more.";
pub const ascii_line =
    "The quick brown fox (jumps) over the lazy dog. It can't be 3.14, she said.\n";

const fold_ascii_line =
    " !\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`" ++
    "abcdefghijklmnopqrstuvwxyz{|}~\n";

const fold_non_ascii_line =
    "ßİıΣίσυφοςἔπεαἈθῆναιΐКириллицаёжикЩукаǅǆǄﬃẞǰ";

const french_line =
    "Le cœur a ses raisons que la raison ne connaît point. " ++
    "Déjà vu, naïve façade, coöperate, garçon, élève, Noël, août, où.\n";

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

const thai_line =
    "ภาษาไทยไม่มีช่องว่าง" ++
    "ระหว่างคำ\n";

const normalization_text =
    "A\u{030A} \u{00C5} café naïve ﬁ ǆ ẛ ﬃ \u{212B} \u{1E0A} \u{1E0C}" ++
    " \u{AC01} \u{D55C} \u{1100}\u{1161}\u{11A8}" ++
    " \u{03D3} \u{03D4} \u{1F82} \u{FDFA}";

fn sampleCodePoints(gpa: Allocator) ![]u21 {
    const code_points = try gpa.alloc(u21, samples_len);
    var index: usize = 0;
    var cp: u21 = 0;
    while (index < code_points.len) : (index += 1) {
        code_points[index] = cp;
        cp = @intCast((@as(u32, cp) + 0x9E37) % 0x110000);
    }
    return code_points;
}

fn decode(gpa: Allocator, bytes: []const u8) ![]u21 {
    var out: std.ArrayList(u21) = .empty;
    errdefer out.deinit(gpa);
    var iterator: unicode.Utf8Iterator = .{ .bytes = bytes, .i = 0 };
    while (iterator.nextCodepoint()) |cp| {
        try out.append(gpa, cp);
    }
    return out.toOwnedSlice(gpa);
}

/// Look up every property of `properties` for each sampled code point.
pub fn lookups(comptime properties: anytype, b: *testingx.B) !void {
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

/// Iterate over the segments of `utf8`.
pub fn segments(comptime iterate: anytype, comptime utf8: []const u8, b: *testingx.B) !void {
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

/// Iterate over the grapheme clusters of `utf8`.
pub fn graphemes(comptime utf8: []const u8, b: *testingx.B) !void {
    b.setBytes(utf8.len);
    var sink: usize = 0;
    defer b.keepAlive(sink);
    while (try b.loop()) {
        var iterator = segment.graphemes(utf8);
        while (iterator.next()) |cluster| sink +%= cluster.len;
    }
}

/// Find every place where a line of `utf8` may wrap.
pub fn lineBreaks(
    comptime options: linebreak.Options,
    comptime utf8: []const u8,
    b: *testingx.B,
) !void {
    b.setBytes(utf8.len);
    var sink: usize = 0;
    defer b.keepAlive(sink);
    while (try b.loop()) {
        var iterator: linebreak.Iterator(options) = .init(utf8);
        while (iterator.next()) |end| sink +%= end;
    }
}

/// Map `utf8` to a new string.
pub fn mapping(comptime map: anytype, comptime utf8: []const u8, b: *testingx.B) !void {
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

/// Fold each code point of `utf8` with `foldFull`.
pub fn foldCodePoints(comptime utf8: []const u8, b: *testingx.B) !void {
    const code_points = try decode(b.allocator, utf8);
    defer b.allocator.free(code_points);
    b.setBytes(@intCast(code_points.len * @sizeOf(u21)));

    var sink: usize = 0;
    defer b.keepAlive(sink);
    while (try b.loop()) {
        for (code_points) |cp| {
            var buffer: [3]u21 = undefined;
            const folded = text.unicode.foldFull(cp, &buffer);
            sink +%= @as(usize, folded[0]) + folded.len;
        }
    }
}

/// Resolve `utf8` as one paragraph.
pub fn resolve(comptime utf8: []const u8, b: *testingx.B) !void {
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
