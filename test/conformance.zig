//! The Unicode Character Database's own test files, run against the public
//! API.
//!
//! The build decides which files these are. `test` embeds the excerpts in
//! `test/data`, which `just regen` cuts from the pinned release. `conformance`
//! embeds the complete files.

const std = @import("std");
const Allocator = std.mem.Allocator;
const testing = std.testing;

const text = @import("text");
const bidi = text.bidi;
const linebreak = text.linebreak;
const normalize = text.normalize;
const segment = text.segment;

const paragraph = @import("paragraph.zig");

test "GraphemeBreakTest.txt" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();

    var count: usize = 0;
    var lines: Lines = .init(@embedFile("GraphemeBreakTest.txt"));
    while (lines.next()) |line| {
        count += 1;
        errdefer std.debug.print("{s}\n", .{line});
        _ = arena.reset(.retain_capacity);
        const input, const breaks = try parseBreaks(arena.allocator(), line);
        for (0..input.len + 1) |index| {
            const expected = std.mem.findScalar(usize, breaks, index) != null;
            try testing.expectEqual(expected, segment.isGraphemeBoundary(input, index));
        }
        var iterator = segment.graphemes(input);
        for (breaks[0 .. breaks.len - 1], breaks[1..]) |start, end| {
            try testing.expectEqualStrings(input[start..end], iterator.next().?);
        }
        try testing.expectEqual(null, iterator.next());
    }
    try testing.expect(count > 500);
}

test "WordBreakTest.txt" {
    try expectBreaks(
        @embedFile("WordBreakTest.txt"),
        segment.isWordBoundary,
        segment.words,
    );
}

test "SentenceBreakTest.txt" {
    try expectBreaks(
        @embedFile("SentenceBreakTest.txt"),
        segment.isSentenceBoundary,
        segment.sentences,
    );
}

/// `÷ 0020 × 0308 ÷ 0020 ÷`: a boundary or its absence around each code point.
/// The predicate and the iterator must both agree with the line.
fn expectBreaks(
    data: []const u8,
    comptime isBoundary: fn ([]const u21, usize) bool,
    comptime iterate: anytype,
) !void {
    var input: std.ArrayList(u21) = .empty;
    defer input.deinit(testing.allocator);
    var boundaries: std.ArrayList(bool) = .empty;
    defer boundaries.deinit(testing.allocator);

    var count: usize = 0;
    var lines: Lines = .init(data);
    while (lines.next()) |line| {
        count += 1;
        errdefer std.debug.print("{s}\n", .{line});
        input.clearRetainingCapacity();
        boundaries.clearRetainingCapacity();
        var tokens = std.mem.tokenizeAny(u8, line, " \t");
        while (tokens.next()) |token| {
            if (std.mem.eql(u8, token, "÷")) {
                try boundaries.append(testing.allocator, true);
            } else if (std.mem.eql(u8, token, "×")) {
                try boundaries.append(testing.allocator, false);
            } else {
                try input.append(testing.allocator, try std.fmt.parseInt(u21, token, 16));
            }
        }
        try testing.expectEqual(input.items.len + 1, boundaries.items.len);

        for (boundaries.items, 0..) |expected, index| {
            errdefer std.debug.print("at {d}: ", .{index});
            try testing.expectEqual(expected, isBoundary(input.items, index));
        }

        var iterator = iterate(input.items);
        var start: usize = 0;
        while (iterator.next()) |piece| {
            const end = std.mem.findScalarPos(bool, boundaries.items, start + 1, true).?;
            try testing.expectEqualSlices(u21, input.items[start..end], piece);
            start = end;
        }
        try testing.expectEqual(input.items.len, start);
    }
    try testing.expect(count > 500);
}

test "LineBreakTest.txt" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();

    var count: usize = 0;
    var lines: Lines = .init(@embedFile("LineBreakTest.txt"));
    while (lines.next()) |line| {
        count += 1;
        errdefer std.debug.print("{s}\n", .{line});
        _ = arena.reset(.retain_capacity);
        const input, const ends = try parseBreaks(arena.allocator(), line);
        inline for (.{ false, true }) |words| {
            var it: linebreak.Iterator(.{ .words = words }) = .init(input);
            for (ends) |end| try testing.expectEqual(end, it.next());
            try testing.expectEqual(null, it.next());
        }
    }
    try testing.expect(count > 500);
}

/// The UTF-8 text of a line, and the offset of each `÷` in it.
fn parseBreaks(allocator: Allocator, line: []const u8) !struct { []const u8, []const usize } {
    var input: std.ArrayList(u8) = .empty;
    var breaks: std.ArrayList(usize) = .empty;
    var tokens = std.mem.tokenizeAny(u8, line, " \t");
    while (tokens.next()) |token| {
        if (std.mem.eql(u8, token, "÷")) {
            try breaks.append(allocator, input.items.len);
        } else if (!std.mem.eql(u8, token, "×")) {
            const cp = try std.fmt.parseInt(u21, token, 16);
            var buffer: [4]u8 = undefined;
            const len = try std.unicode.utf8Encode(cp, &buffer);
            try input.appendSlice(allocator, buffer[0..len]);
        }
    }
    return .{ input.items, breaks.items };
}

test "NormalizationTest.txt" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();

    var count: usize = 0;
    var lines: Lines = .init(@embedFile("NormalizationTest.txt"));
    while (lines.next()) |line| {
        count += 1;
        if (line[0] == '@') continue;
        errdefer std.debug.print("{s}\n", .{line});
        _ = arena.reset(.retain_capacity);
        const allocator = arena.allocator();

        var fields = std.mem.splitScalar(u8, line, ';');
        var columns: [5][]const u21 = undefined;
        for (&columns) |*column| {
            column.* = try parseNumbers(u21, allocator, fields.next().?, 16);
        }

        // The header of the file states these identities: `form` of each source
        // column is the target column.
        const canonical = [_]usize{ 0, 1, 2 };
        const compatible = [_]usize{ 3, 4 };
        for (canonical) |source| {
            try expectNormalized(allocator, .nfc, columns[source], columns[1]);
            try expectNormalized(allocator, .nfd, columns[source], columns[2]);
        }
        for (compatible) |source| {
            try expectNormalized(allocator, .nfc, columns[source], columns[3]);
            try expectNormalized(allocator, .nfd, columns[source], columns[4]);
        }
        for (columns) |source| {
            try expectNormalized(allocator, .nfkc, source, columns[3]);
            try expectNormalized(allocator, .nfkd, source, columns[4]);
        }
    }
    try testing.expect(count > 500);
}

fn expectNormalized(
    allocator: Allocator,
    form: normalize.Form,
    input: []const u21,
    expected: []const u21,
) !void {
    errdefer std.debug.print("{t} of {any}\n", .{ form, input });
    const actual = try normalize.normalize(allocator, form, input);
    try testing.expectEqualSlices(u21, expected, actual);
}

test "BidiTest.txt" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();

    // `@Levels:` and `@Reorder:` hold for the data lines that follow them.
    var levels: []const u8 = "";
    var order: []const u8 = "";
    var count: usize = 0;
    var lines: Lines = .init(@embedFile("BidiTest.txt"));
    while (lines.next()) |line| {
        count += 1;
        if (std.mem.cutPrefix(u8, line, "@Levels:")) |rest| {
            levels = rest;
            continue;
        }
        if (std.mem.cutPrefix(u8, line, "@Reorder:")) |rest| {
            order = rest;
            continue;
        }
        errdefer std.debug.print("{s}\n", .{line});
        _ = arena.reset(.retain_capacity);
        const allocator = arena.allocator();

        var input: std.ArrayList(u21) = .empty;
        const classes, const directions = std.mem.cutScalar(u8, line, ';').?;
        var names = std.mem.tokenizeAny(u8, classes, " \t");
        while (names.next()) |name| {
            const class = std.meta.stringToEnum(bidi.Class, name).?;
            try input.append(allocator, representative(class));
        }

        const bits = try std.fmt.parseInt(u3, std.mem.trim(u8, directions, " \t"), 16);
        for ([_]bidi.Direction{ .auto, .ltr, .rtl }, 0..) |direction, bit| {
            if (bits >> @intCast(bit) & 1 == 0) continue;
            errdefer std.debug.print("{t}: ", .{direction});
            const resolved = try paragraph.resolve(allocator, input.items, direction);
            try expectResolved(allocator, levels, order, resolved);
        }
    }
    try testing.expect(count > 500);
}

test "BidiCharacterTest.txt" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();

    var count: usize = 0;
    var lines: Lines = .init(@embedFile("BidiCharacterTest.txt"));
    while (lines.next()) |line| {
        count += 1;
        errdefer std.debug.print("{s}\n", .{line});
        _ = arena.reset(.retain_capacity);
        const allocator = arena.allocator();

        var fields = std.mem.splitScalar(u8, line, ';');
        const input = try parseNumbers(u21, allocator, fields.next().?, 16);
        const directions = [_]bidi.Direction{ .ltr, .rtl, .auto };
        const direction = directions[try std.fmt.parseInt(usize, fields.next().?, 10)];
        const paragraph_level = try std.fmt.parseInt(u8, fields.next().?, 10);

        const resolved = try paragraph.resolve(allocator, input, direction);
        try testing.expectEqual(paragraph_level, resolved.paragraph_level);
        try expectResolved(allocator, fields.next().?, fields.next().?, resolved);
    }
    try testing.expect(count > 500);
}

/// `levels` has an `x` for each character rule X9 removes.
fn expectResolved(
    allocator: Allocator,
    levels: []const u8,
    order: []const u8,
    resolved: paragraph.Resolved,
) !void {
    var index: usize = 0;
    var tokens = std.mem.tokenizeAny(u8, levels, " \t");
    while (tokens.next()) |token| : (index += 1) {
        if (std.mem.eql(u8, token, "x")) {
            const removed = std.mem.findScalar(usize, resolved.order, index) == null;
            try testing.expect(removed);
            continue;
        }
        errdefer std.debug.print("levels{s} got {any}\n", .{ levels, resolved.levels });
        const expected = try std.fmt.parseInt(u8, token, 10);
        try testing.expectEqual(expected, resolved.levels[index]);
    }
    try testing.expectEqual(index, resolved.levels.len);
    const expected_order = try parseNumbers(usize, allocator, order, 10);
    try testing.expectEqualSlices(usize, expected_order, resolved.order);
}

/// One code point of each class. None is a paired bracket, which BidiTest.txt
/// assumes.
fn representative(class: bidi.Class) u21 {
    return switch (class) {
        .L => 'a',
        .R => 0x05D0,
        .AL => 0x0627,
        .EN => '0',
        .ES => '+',
        .ET => '#',
        .AN => 0x0660,
        .CS => ',',
        .NSM => 0x0300,
        .BN => 0x00AD,
        .B => 0x2029,
        .S => 0x0009,
        .WS => ' ',
        .ON => '!',
        .LRE => 0x202A,
        .LRO => 0x202D,
        .RLE => 0x202B,
        .RLO => 0x202E,
        .PDF => 0x202C,
        .LRI => 0x2066,
        .RLI => 0x2067,
        .FSI => 0x2068,
        .PDI => 0x2069,
    };
}

fn parseNumbers(
    comptime T: type,
    allocator: Allocator,
    list: []const u8,
    base: u8,
) ![]const T {
    var out: std.ArrayList(T) = .empty;
    var tokens = std.mem.tokenizeAny(u8, list, " \t");
    while (tokens.next()) |token| {
        try out.append(allocator, try std.fmt.parseInt(T, token, base));
    }
    return out.items;
}

/// The lines of a UCD file without comments and blank lines.
const Lines = struct {
    lines: std.mem.SplitIterator(u8, .scalar),

    fn init(data: []const u8) Lines {
        return .{ .lines = std.mem.splitScalar(u8, data, '\n') };
    }

    fn next(self: *Lines) ?[]const u8 {
        while (self.lines.next()) |raw| {
            const end = std.mem.findScalar(u8, raw, '#') orelse raw.len;
            const line = std.mem.trim(u8, raw[0..end], " \t\r");
            if (line.len > 0) return line;
        }
        return null;
    }
};
