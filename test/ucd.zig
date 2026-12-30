//! Every property and mapping, compared with the raw files of the Unicode
//! Character Database for every code point, and normalization compared with a
//! reference that follows the definitions of the core specification.
//!
//! The parser below shares no code with `tools/gen.zig`. UAX #44 and the
//! headers of the files describe the formats.

const std = @import("std");
const Allocator = std.mem.Allocator;
const testing = std.testing;

const text = @import("text");
const bidi = text.bidi;
const linebreak = text.linebreak;
const normalize = text.normalize;
const segment = text.segment;
const unicode = text.unicode;

const generate = @import("generate.zig");

const code_points = 0x110000;

test "the files are the release the package names" {
    const first_line, _ = std.mem.cutScalar(u8, @embedFile("Scripts.txt"), '\n').?;
    try testing.expectEqualStrings("# Scripts-" ++ unicode.version ++ ".txt", first_line);
}

test "UnicodeData.txt and SpecialCasing.txt" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    // The defaults of UAX #44: Cn, 0, no, and a mapping to itself.
    const category = try filled(unicode.Category, allocator, .Cn);
    const combining_class = try filled(u8, allocator, 0);
    const mirrored = try filled(bool, allocator, false);
    const upper = try identity(allocator);
    const lower = try identity(allocator);
    const title = try identity(allocator);

    var entries: UnicodeData = .init;
    while (try entries.next()) |entry| {
        const first, const end = .{ entry.first, @as(usize, entry.last) + 1 };
        @memset(category[first..end], try parseValue(unicode.Category, entry.fields[2]));
        @memset(combining_class[first..end], try std.fmt.parseInt(u8, entry.fields[3], 10));
        @memset(mirrored[first..end], std.mem.eql(u8, entry.fields[9], "Y"));
        // No range has a mapping. An empty titlecase field means the uppercase
        // mapping, and any other empty field the code point itself.
        const title_field = if (entry.fields[14].len > 0) entry.fields[14] else entry.fields[12];
        if (entry.fields[12].len > 0) upper[first] = try .parse(entry.fields[12]);
        if (entry.fields[13].len > 0) lower[first] = try .parse(entry.fields[13]);
        if (title_field.len > 0) title[first] = try .parse(title_field);
    }

    try expectProperty(unicode.Category, category, unicode.category);
    try expectProperty(u8, combining_class, normalize.combiningClass);
    try expectProperty(bool, mirrored, bidi.isMirrored);
    try expectSimple(upper, unicode.toUpper);
    try expectSimple(lower, unicode.toLower);
    try expectSimple(title, unicode.toTitle);

    // The group of a category is the first letter of its name.
    try expectGroup(category, "L", unicode.isLetter);
    try expectGroup(category, "M", unicode.isMark);
    try expectGroup(category, "N", unicode.isNumber);
    try expectGroup(category, "P", unicode.isPunctuation);
    try expectGroup(category, "S", unicode.isSymbol);
    try expectGroup(category, "Z", unicode.isSeparator);
    try expectGroup(category, "C", unicode.isOther);
    try expectGroup(category, "Cc", unicode.isControl);
    try expectGroup(category, "Cs", unicode.isSurrogate);
    try expectGroup(category, "Co", unicode.isPrivateUse);
    try expectGroup(category, "Cn", unicode.isUnassigned);
    for (category, 0..) |value, cp| {
        try testing.expectEqual(value != .Cn, unicode.isAssigned(@intCast(cp)));
    }

    // `code; lower; title; upper; (conditions;)?`. Only the mappings without
    // a condition belong to one code point.
    var lines: Records = .init(@embedFile("SpecialCasing.txt"), .data);
    while (try lines.next()) |line| {
        var record = line;
        const mappings = .{ lower, title, upper };
        const fields = .{ record.field(), record.field(), record.field() };
        if (record.field().len > 0) continue;
        inline for (mappings, fields) |mapping, field| {
            mapping[record.first] = try .parse(field);
        }
    }
    try expectFull(upper, unicode.toUpperFull);
    try expectFull(lower, unicode.toLowerFull);
    try expectFull(title, unicode.toTitleFull);
}

test "CaseFolding.txt" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const simple = try identity(arena.allocator());
    const full = try identity(arena.allocator());

    var lines: Records = .init(@embedFile("CaseFolding.txt"), .data);
    while (try lines.next()) |line| {
        var record = line;
        const status = record.field()[0];
        const mapping: Mapping = try .parse(record.field());
        // C belongs to both foldings. T is for Turkic languages only.
        if (status == 'C' or status == 'S') simple[record.first] = mapping;
        if (status == 'C' or status == 'F') full[record.first] = mapping;
    }
    try expectSimple(simple, unicode.foldSimple);
    try expectFull(full, unicode.foldFull);
}

test "Blocks.txt" {
    const allocator = testing.allocator;
    const data = @embedFile("Blocks.txt");
    const expected = try enumerated(unicode.Block, allocator, data, null);
    defer allocator.free(expected);
    try expectProperty(unicode.Block, expected, unicode.block);

    var ranges: std.enums.EnumMap(unicode.Block, unicode.BlockRange) = .{};
    var lines: Records = .init(data, .data);
    while (try lines.next()) |line| {
        var record = line;
        const block = try parseValue(unicode.Block, record.field());
        ranges.put(block, .{ .start = record.first, .end = record.last, .block = block });
    }
    for (std.enums.values(unicode.Block)) |block| {
        try testing.expectEqual(ranges.get(block), unicode.blockRange(block));
    }
}

test "enumerated properties" {
    const derived = @embedFile("DerivedCoreProperties.txt");
    try expectEnumerated(unicode.Script, @embedFile("Scripts.txt"), null, unicode.script);
    const joining = @embedFile("DerivedJoiningType.txt");
    try expectEnumerated(unicode.JoiningType, joining, null, unicode.joiningType);
    const vertical = @embedFile("VerticalOrientation.txt");
    try expectEnumerated(unicode.VerticalOrientation, vertical, null, unicode.verticalOrientation);
    try expectEnumerated(bidi.Class, @embedFile("DerivedBidiClass.txt"), null, bidi.class);
    try expectEnumerated(segment.InCb, derived, "InCB", segment.indicConjunctBreak);
    try expectEnumerated(
        segment.GraphemeBreak,
        @embedFile("GraphemeBreakProperty.txt"),
        null,
        segment.graphemeBreak,
    );
    try expectEnumerated(
        segment.WordBreak,
        @embedFile("WordBreakProperty.txt"),
        null,
        segment.wordBreak,
    );
    try expectEnumerated(
        segment.SentenceBreak,
        @embedFile("SentenceBreakProperty.txt"),
        null,
        segment.sentenceBreak,
    );
}

test "script codes" {
    var codes: std.enums.EnumMap(unicode.Script, []const u8) = .{};
    var lines = std.mem.splitScalar(u8, @embedFile("PropertyValueAliases.txt"), '\n');
    while (lines.next()) |line| {
        var fields = std.mem.tokenizeAny(u8, line, " ;");
        if (!std.mem.eql(u8, fields.next() orelse continue, "sc")) continue;
        const code = fields.next().?;
        const name = fields.next().?;
        // No character has this script.
        if (std.mem.eql(u8, name, "Katakana_Or_Hiragana")) continue;
        codes.put(try parseValue(unicode.Script, name), code);
    }
    for (std.enums.values(unicode.Script)) |script| {
        const expected = codes.get(script) orelse return error.NoCode;
        try testing.expectEqualStrings(expected, &unicode.scriptCode(script));
    }
}

test "LineBreak.txt" {
    const Raw = enum {
        // zig fmt: off
        AI, AK, AL, AP, AS, B2, BA, BB, BK, CB, CJ, CL, CM, CP, CR, EB, EM,
        EX, GL, H2, H3, HH, HL, HY, ID, IN, IS, JL, JT, JV, LF, NL, NS, NU,
        OP, PO, PR, QU, RI, SA, SG, SP, SY, VF, VI, WJ, XX, ZW, ZWJ,
        // zig fmt: on
    };
    const raw = try enumerated(Raw, testing.allocator, @embedFile("LineBreak.txt"), null);
    defer testing.allocator.free(raw);
    for (raw, 0..) |value, index| {
        const cp: u21 = @intCast(index);
        errdefer std.debug.print("U+{X:0>4}\n", .{cp});
        const category = unicode.category(cp);
        const expected: linebreak.Class = switch (value) {
            // LB1
            .AI, .SG, .XX => .AL,
            .CJ => .NS,
            .SA => switch (category) {
                .Mn, .Mc => .CM,
                else => switch (unicode.script(cp)) {
                    .Thai, .Lao, .Khmer => .SA,
                    // The extended blocks are for languages without weights.
                    .Myanmar => if (cp < 0x1040) .SA else .AL,
                    else => .AL,
                },
            },
            // LB15a, LB15b
            .QU => switch (category) {
                .Pi => .initial_quote,
                .Pf => .final_quote,
                else => .QU,
            },
            // LB28a
            .AL => if (cp == 0x25CC) .dotted_circle else .AL,
            inline else => |tag| @field(linebreak.Class, @tagName(tag)),
        };
        try testing.expectEqual(expected, linebreak.class(cp));
    }
}

test "EastAsianWidth.txt" {
    // LB19a: between two East Asian characters, a line may break after a closing
    // quotation mark. After any other character it may not.
    const Width = enum { A, F, H, N, Na, W };
    const data = @embedFile("EastAsianWidth.txt");
    const widths = try enumerated(Width, testing.allocator, data, null);
    defer testing.allocator.free(widths);
    for (widths, 0..) |width, index| {
        const cp: u21 = @intCast(index);
        errdefer std.debug.print("U+{X:0>4}\n", .{cp});
        switch (linebreak.class(cp)) {
            // A line ends after these, or LB10 takes them for a letter.
            .BK, .CR, .LF, .NL, .SP, .ZW, .CM, .ZWJ => continue,
            else => {},
        }
        var buffer: [10]u8 = undefined;
        const len: usize = std.unicode.utf8Encode(cp, &buffer) catch continue;
        const rest = "”中";
        @memcpy(buffer[len..][0..rest.len], rest);
        var it: linebreak.Iterator(.{ .words = false }) = .init(buffer[0 .. len + rest.len]);
        const wide = width == .F or width == .W or width == .H;
        try testing.expectEqual(if (wide) len + 3 else len + 6, it.next());
    }
}

test "a skin tone stays with a pictograph that no character has yet" {
    // LB30b. No other rule joins these classes to a skin tone.
    const reserved = try filled(bool, testing.allocator, false);
    defer testing.allocator.free(reserved);
    var lines: Records = .init(@embedFile("emoji-data.txt"), .data);
    while (try lines.next()) |line| {
        var record = line;
        if (!std.mem.eql(u8, record.field(), "Extended_Pictographic")) continue;
        for (record.first..@as(usize, record.last) + 1) |cp| {
            reserved[cp] = unicode.isUnassigned(@intCast(cp));
        }
    }
    for (reserved, 0..) |is_reserved, index| {
        const cp: u21 = @intCast(index);
        errdefer std.debug.print("U+{X:0>4}\n", .{cp});
        const class = linebreak.class(cp);
        if (class != .AL and class != .ID and class != .EB) continue;
        var buffer: [8]u8 = undefined;
        const len: usize = std.unicode.utf8Encode(cp, &buffer) catch continue;
        const tone = "\u{1f3fb}";
        @memcpy(buffer[len..][0..tone.len], tone);
        var it: linebreak.Iterator(.{ .words = false }) = .init(buffer[0 .. len + tone.len]);
        const joined = is_reserved or class == .EB;
        try testing.expectEqual(if (joined) len + 4 else len, it.next());
    }
}

test "BidiBrackets.txt" {
    const Bracket = struct { cp: u21, partner: u21, opens: bool };
    var brackets: std.ArrayList(Bracket) = .empty;
    defer brackets.deinit(testing.allocator);
    var lines: Records = .init(@embedFile("BidiBrackets.txt"), .data);
    while (try lines.next()) |line| {
        var record = line;
        const partner = try parseCodePoint(record.field());
        const opens = std.mem.eql(u8, record.field(), "o");
        const bracket: Bracket = .{ .cp = record.first, .partner = partner, .opens = opens };
        try brackets.append(testing.allocator, bracket);
    }
    try testing.expect(brackets.items.len > 100);
    for (brackets.items) |open| {
        if (!open.opens) continue;
        for (brackets.items) |close| {
            if (close.opens) continue;
            errdefer std.debug.print("U+{X:0>4} U+{X:0>4}\n", .{ open.cp, close.cp });
            // As a pair, both brackets take the R before them (N0). Alone, the
            // closing one is between R and L, and takes the paragraph's L (N2).
            const input = [_]u21{ 0x05D0, open.cp, 0x05D0, close.cp, 'a' };
            var scratch: [input.len]bidi.Scratch = undefined;
            var levels: [input.len]u8 = undefined;
            _ = bidi.resolve(&input, .ltr, &scratch, &levels);
            const pairs = canonicalBracket(open.partner) == canonicalBracket(close.cp);
            try testing.expectEqual(@as(u8, @intFromBool(pairs)), levels[3]);
        }
    }
}

/// BD16 treats U+232A and U+3009 as equivalent.
fn canonicalBracket(cp: u21) u21 {
    return if (cp == 0x232A) 0x3009 else cp;
}

test "binary properties" {
    const derived = @embedFile("DerivedCoreProperties.txt");
    const emoji = @embedFile("emoji-data.txt");
    try expectBinary(@embedFile("PropList.txt"), "White_Space", unicode.isWhiteSpace);
    try expectBinary(emoji, "Extended_Pictographic", segment.isExtendedPictographic);
    try expectBinary(emoji, "Emoji_Presentation", isEmojiAlone);
    try expectBinary(derived, "Cased", unicode.isCased);
    try expectBinary(derived, "Case_Ignorable", unicode.isCaseIgnorable);
    try expectBinary(derived, "ID_Start", unicode.isIdStart);
    try expectBinary(derived, "ID_Continue", unicode.isIdContinue);
    try expectBinary(derived, "XID_Start", unicode.isXidStart);
    try expectBinary(derived, "XID_Continue", unicode.isXidContinue);
}

/// A cluster of one character is an emoji when that is its default.
fn isEmojiAlone(cp: u21) bool {
    var buffer: [4]u8 = undefined;
    const len = std.unicode.utf8Encode(cp, &buffer) catch return false;
    return segment.isEmoji(buffer[0..len]);
}

test "BidiMirroring.txt" {
    const expected = try filled(?u21, testing.allocator, null);
    defer testing.allocator.free(expected);
    var lines: Records = .init(@embedFile("BidiMirroring.txt"), .data);
    while (try lines.next()) |line| {
        var record = line;
        expected[record.first] = try parseCodePoint(record.field());
    }
    try expectProperty(?u21, expected, bidi.mirror);
}

fn expectEnumerated(
    comptime T: type,
    data: []const u8,
    property: ?[]const u8,
    comptime actual: fn (u21) T,
) !void {
    const expected = try enumerated(T, testing.allocator, data, property);
    defer testing.allocator.free(expected);
    errdefer std.debug.print("{s}\n", .{@typeName(T)});
    try expectProperty(T, expected, actual);
}

fn expectBinary(data: []const u8, property: []const u8, comptime actual: fn (u21) bool) !void {
    const expected = try filled(bool, testing.allocator, false);
    defer testing.allocator.free(expected);
    var lines: Records = .init(data, .data);
    while (try lines.next()) |line| {
        var record = line;
        if (!std.mem.eql(u8, record.field(), property)) continue;
        @memset(expected[record.first .. @as(usize, record.last) + 1], true);
    }
    errdefer std.debug.print("{s}\n", .{property});
    try expectProperty(bool, expected, actual);
}

fn expectGroup(
    category: []const unicode.Category,
    prefix: []const u8,
    comptime actual: fn (u21) bool,
) !void {
    var members: std.enums.EnumSet(unicode.Category) = .empty;
    for (std.enums.values(unicode.Category)) |value| {
        if (std.mem.startsWith(u8, @tagName(value), prefix)) members.insert(value);
    }
    errdefer std.debug.print("{s}\n", .{prefix});
    for (category, 0..) |value, cp| {
        errdefer std.debug.print("U+{X:0>4}\n", .{cp});
        try testing.expectEqual(members.contains(value), actual(@intCast(cp)));
    }
}

fn expectProperty(comptime T: type, expected: []const T, comptime actual: fn (u21) T) !void {
    for (expected, 0..) |value, cp| {
        errdefer std.debug.print("U+{X:0>4}\n", .{cp});
        try testing.expectEqual(value, actual(@intCast(cp)));
    }
}

fn expectSimple(expected: []const Mapping, comptime actual: fn (u21) u21) !void {
    for (expected, 0..) |mapping, cp| {
        errdefer std.debug.print("U+{X:0>4}\n", .{cp});
        try testing.expectEqual(mapping.buffer[0], actual(@intCast(cp)));
    }
}

fn expectFull(
    expected: []const Mapping,
    comptime actual: fn (u21, *[3]u21) []const u21,
) !void {
    for (expected, 0..) |mapping, cp| {
        errdefer std.debug.print("U+{X:0>4}\n", .{cp});
        var buffer: [3]u21 = undefined;
        const sequence = actual(@intCast(cp), &buffer);
        try testing.expectEqualSlices(u21, mapping.buffer[0..mapping.len], sequence);
    }
}

/// A case mapping, one to three code points.
const Mapping = struct {
    buffer: [3]u21,
    len: u8,

    fn parse(field: []const u8) !Mapping {
        var mapping: Mapping = .{ .buffer = undefined, .len = 0 };
        var tokens = std.mem.tokenizeScalar(u8, field, ' ');
        while (tokens.next()) |token| : (mapping.len += 1) {
            mapping.buffer[mapping.len] = try parseCodePoint(token);
        }
        return mapping;
    }
};

fn identity(allocator: Allocator) ![]Mapping {
    const mappings = try allocator.alloc(Mapping, code_points);
    for (mappings, 0..) |*mapping, cp| {
        mapping.* = .{ .buffer = .{ @intCast(cp), 0, 0 }, .len = 1 };
    }
    return mappings;
}

fn filled(comptime T: type, allocator: Allocator, value: T) ![]T {
    const values = try allocator.alloc(T, code_points);
    @memset(values, value);
    return values;
}

/// The value of an enumerated property for every code point. `property` names
/// it in a file that lists several.
fn enumerated(
    comptime T: type,
    allocator: Allocator,
    data: []const u8,
    property: ?[]const u8,
) ![]T {
    const values = try allocator.alloc(T, code_points);
    errdefer allocator.free(values);
    // A later `@missing` line overrides an earlier one, and data overrides
    // both.
    for ([_]Records.Kind{ .missing, .data }) |kind| {
        var lines: Records = .init(data, kind);
        while (try lines.next()) |line| {
            var record = line;
            if (property) |name| {
                if (!std.mem.eql(u8, record.field(), name)) continue;
            }
            const value = try parseValue(T, record.field());
            @memset(values[record.first .. @as(usize, record.last) + 1], value);
        }
    }
    return values;
}

/// The value `name` spells. Matching ignores case, spaces, hyphens, and
/// underscores, as rule UAX44-LM3 says.
fn parseValue(comptime T: type, name: []const u8) !T {
    // The data lines of DerivedBidiClass.txt have the short names, and its
    // `@missing` lines the long ones, from PropertyValueAliases.txt.
    if (T == bidi.Class) {
        const long: std.StaticStringMap(bidi.Class) = .initComptime(.{
            .{ "Left_To_Right", .L },
            .{ "Right_To_Left", .R },
            .{ "Arabic_Letter", .AL },
            .{ "European_Terminator", .ET },
        });
        if (long.get(name)) |class| return class;
    }
    // The data has the short names, and the package the long ones.
    if (T == unicode.VerticalOrientation) {
        const long: std.StaticStringMap(unicode.VerticalOrientation) = .initComptime(.{
            .{ "R", .rotated },
            .{ "U", .upright },
            .{ "Tr", .transformed_rotated },
            .{ "Tu", .transformed_upright },
        });
        return long.get(name) orelse error.UnknownValue;
    }
    if (T == unicode.JoiningType and std.mem.eql(u8, name, "Non_Joining")) return .U;
    for (std.enums.values(T)) |value| {
        if (matches(@tagName(value), name)) return value;
    }
    std.debug.print("no {s} is named {s}\n", .{ @typeName(T), name });
    return error.UnknownValue;
}

fn matches(a: []const u8, b: []const u8) bool {
    const ignored = " -_";
    var left = std.mem.tokenizeAny(u8, a, ignored);
    var right = std.mem.tokenizeAny(u8, b, ignored);
    var x: []const u8 = "";
    var y: []const u8 = "";
    while (true) {
        if (x.len == 0) x = left.next() orelse "";
        if (y.len == 0) y = right.next() orelse "";
        const len = @min(x.len, y.len);
        if (len == 0) return x.len == y.len;
        if (!std.ascii.eqlIgnoreCase(x[0..len], y[0..len])) return false;
        x, y = .{ x[len..], y[len..] };
    }
}

fn parseCodePoint(field: []const u8) !u21 {
    return std.fmt.parseInt(u21, field, 16);
}

/// The lines `code point or range; field; ...` of a UCD file.
const Records = struct {
    lines: std.mem.SplitIterator(u8, .scalar),
    kind: Kind,

    /// `@missing` lines are comments that give the default of a range.
    const Kind = enum { data, missing };

    const Record = struct {
        first: u21,
        last: u21,
        rest: std.mem.SplitIterator(u8, .scalar),

        /// The next field, empty after the last one.
        fn field(self: *Record) []const u8 {
            return std.mem.trim(u8, self.rest.next() orelse "", " \t\r");
        }
    };

    fn init(data: []const u8, kind: Kind) Records {
        return .{ .lines = std.mem.splitScalar(u8, data, '\n'), .kind = kind };
    }

    fn next(self: *Records) !?Record {
        while (self.lines.next()) |line| {
            const content = switch (self.kind) {
                .data => line[0 .. std.mem.findScalar(u8, line, '#') orelse line.len],
                .missing => std.mem.cutPrefix(u8, line, "# @missing: ") orelse continue,
            };
            var record: Record = .{
                .first = 0,
                .last = 0,
                .rest = std.mem.splitScalar(u8, content, ';'),
            };
            const range = record.field();
            if (range.len == 0) continue;
            const first, const last = std.mem.cut(u8, range, "..") orelse .{ range, range };
            record.first = try parseCodePoint(first);
            record.last = try parseCodePoint(last);
            return record;
        }
        return null;
    }
};

/// The entries of UnicodeData.txt. A pair of lines whose names end in
/// `First>` and `Last>` is one entry.
const UnicodeData = struct {
    lines: std.mem.SplitIterator(u8, .scalar),

    const Entry = struct { first: u21, last: u21, fields: [15][]const u8 };

    const init: UnicodeData = .{
        .lines = std.mem.splitScalar(u8, @embedFile("UnicodeData.txt"), '\n'),
    };

    fn next(self: *UnicodeData) !?Entry {
        var range_first: ?u21 = null;
        while (self.lines.next()) |line| {
            if (line.len == 0) continue;
            var entry: Entry = undefined;
            var fields = std.mem.splitScalar(u8, line, ';');
            for (&entry.fields) |*field| field.* = fields.next().?;
            entry.last = try parseCodePoint(entry.fields[0]);
            entry.first = range_first orelse entry.last;
            if (!std.mem.endsWith(u8, entry.fields[1], ", First>")) return entry;
            range_first = entry.last;
        }
        return null;
    }
};

test "normalization agrees with the definitions on related characters" {
    const reference = try loadReference();
    var prng: std.Random.DefaultPrng = .init(testing.random_seed);
    const rng = prng.random();

    // Characters picked from the whole database rarely interact. Each round
    // picks a few, and mixes them with everything they decompose to.
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    for (0..1000) |_| {
        _ = arena.reset(.retain_capacity);
        const allocator = arena.allocator();
        var alphabet: std.ArrayList(u21) = .empty;
        const kinds = [_][]const u21{
            reference.primary,
            reference.primary,
            reference.excluded,
            reference.singletons,
            reference.compatible,
        };
        for (kinds) |kind| {
            const cp = kind[rng.uintLessThan(usize, kind.len)];
            try alphabet.append(allocator, cp);
            try alphabet.appendSlice(allocator, reference.mappings.get(cp).?.to);
            try reference.decompose(allocator, &alphabet, cp, .compatible);
        }
        for (0..4) |_| {
            const index = rng.uintLessThan(usize, reference.marks.len);
            try alphabet.append(allocator, reference.marks[index]);
        }
        try generate.random(agreesWithReference, alphabet.items, 8, 20);
    }
}

test "normalization agrees with the definitions on long runs of marks" {
    const reference = try loadReference();
    var alphabet: std.ArrayList(u21) = .empty;
    defer alphabet.deinit(testing.allocator);
    // Every combining class once, and bases with composites of several.
    var seen: std.bit_set.Static(256) = .empty;
    for (reference.marks) |cp| {
        const class = reference.classes[cp];
        if (seen.isSet(class)) continue;
        seen.set(class);
        try alphabet.append(testing.allocator, cp);
    }
    try alphabet.appendSlice(testing.allocator, &.{ 'a', 'o', 's', 0x03C9, 0x0301, 0x0323 });
    try generate.random(agreesWithReference, alphabet.items, 40, 200);
}

test "normalization agrees with the definitions on Hangul" {
    // The first and last jamo of each kind and their neighbors, U+11A7 before
    // the first trailing consonant, LV and LVT syllables, and U+3131, whose
    // compatibility decomposition is a jamo.
    const alphabet = [_]u21{
        0x10FF, 0x1100, 0x1112, 0x1113, 0x1160, 0x1161, 0x1175, 0x1176, 0x11A7, 0x11A8,
        0x11C2, 0x11C3, 0xABFF, 0xAC00, 0xAC01, 0xAC1C, 0xD788, 0xD7A3, 0xD7A4, 0x3131,
        0x0301,
    };
    _ = try loadReference();
    try generate.exhaustive(agreesWithReference, &alphabet, 2);
    try generate.random(agreesWithReference, &alphabet, 6, 3000);
}

test "only primary composites compose" {
    // Every pair of a first and a second part of a canonical mapping, with a
    // starter that composes with nothing after each pair.
    const reference = try loadReference();
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    var firsts: std.array_hash_map.Auto(u21, void) = .empty;
    var seconds: std.array_hash_map.Auto(u21, void) = .empty;
    for ([_][]const u21{ reference.primary, reference.excluded }) |composites| {
        for (composites) |cp| {
            const mapping = reference.mappings.get(cp).?.to;
            try firsts.put(allocator, mapping[0], {});
            try seconds.put(allocator, mapping[1], {});
        }
    }
    var input: std.ArrayList(u21) = .empty;
    for (firsts.keys()) |first| {
        input.clearRetainingCapacity();
        for (seconds.keys()) |second| {
            try input.appendSlice(allocator, &.{ first, second, 0 });
        }
        const expected = try reference.normalized(allocator, .nfc, input.items);
        const actual = try normalize.normalize(allocator, .nfc, input.items);
        try testing.expectEqualSlices(u21, expected, actual);
    }
}

test "every code point that NFC keeps and NFD splits is a pair" {
    var buffer: [256]u8 = undefined;
    for (0..unicode.max_code_point + 1) |index| {
        const cp: u21 = @intCast(index);
        errdefer std.debug.print("U+{X:0>4}\n", .{cp});
        var fixed: std.heap.FixedBufferAllocator = .init(&buffer);
        const allocator = fixed.allocator();
        const nfd = try normalize.normalize(allocator, .nfd, &.{cp});
        const splits = !std.mem.eql(u21, nfd, &.{cp});
        const kept = try normalize.isNormalized(allocator, .nfc, &.{cp});
        try testing.expectEqual(!kept, normalize.isCompositionExcluded(cp));
        const pair = normalize.decomposePair(cp) orelse {
            try testing.expect(!splits or !kept);
            continue;
        };
        try testing.expect(splits);
        try testing.expect(kept);
        try testing.expectEqual(cp, normalize.composePair(pair[0], pair[1]));
        const parts = try normalize.normalize(allocator, .nfd, &pair);
        try testing.expectEqualSlices(u21, nfd, parts);
    }
}

test "a step gives the canonical mapping of every code point" {
    const reference = try loadReference();
    for (0..unicode.max_code_point + 1) |index| {
        const cp: u21 = @intCast(index);
        errdefer std.debug.print("U+{X:0>4}\n", .{cp});
        const step = normalize.decomposeStep(cp);
        const mapping = reference.mappings.get(cp);
        if (mapping == null or mapping.?.kind == .compatible) {
            try testing.expectEqual(null, step);
            continue;
        }
        const first, const second = step.?;
        const to = mapping.?.to;
        if (to.len < 3) {
            try testing.expectEqual(to[0], first);
            try testing.expectEqual(if (to.len == 2) to[1] else null, second);
            continue;
        }
        // The reference splits a syllable with three jamo at once.
        try testing.expectEqualSlices(u21, to[0..2], reference.mappings.get(first).?.to);
        try testing.expectEqual(to[2], second);
    }
}

test "a code point absent from Part 1 of NormalizationTest.txt normalizes to itself" {
    const reference = try loadReference();
    const listed = try filled(bool, testing.allocator, false);
    defer testing.allocator.free(listed);
    const data = @embedFile("NormalizationTest.txt");
    _, const from_part_1 = std.mem.cut(u8, data, "\n@Part1").?;
    const part_1, _ = std.mem.cut(u8, from_part_1, "\n@Part2").?;
    var lines = std.mem.splitScalar(u8, part_1, '\n');
    _ = lines.next();
    while (lines.next()) |line| {
        if (line.len == 0 or line[0] == '#') continue;
        const source, _ = std.mem.cutScalar(u8, line, ';').?;
        listed[try parseCodePoint(source)] = true;
    }

    // One text of them all, because a million calls take too long. U+0000
    // stands before each code point that could reorder or compose with the one
    // before it.
    const interacts = try filled(bool, testing.allocator, false);
    defer testing.allocator.free(interacts);
    for (reference.marks) |cp| interacts[cp] = true;
    for (reference.primary) |cp| interacts[reference.mappings.get(cp).?.to[1]] = true;
    var input: std.ArrayList(u21) = .empty;
    defer input.deinit(testing.allocator);
    for (listed, interacts, 0..) |is_listed, separate, cp| {
        if (is_listed) continue;
        if (separate) try input.append(testing.allocator, 0);
        try input.append(testing.allocator, @intCast(cp));
    }
    for (std.enums.values(normalize.Form)) |form| {
        const actual = try normalize.normalize(testing.allocator, form, input.items);
        defer testing.allocator.free(actual);
        errdefer std.debug.print("{t}\n", .{form});
        try testing.expectEqualSlices(u21, input.items, actual);
    }
}

fn agreesWithReference(allocator: Allocator, input: []const u21) !bool {
    const reference = try loadReference();
    for (std.enums.values(normalize.Form)) |form| {
        const expected = try reference.normalized(allocator, form, input);
        const actual = try normalize.normalize(allocator, form, input);
        if (!std.mem.eql(u21, expected, actual)) return false;
    }
    return true;
}

var loaded: ?Reference = null;

/// `generate.Check` has no context, so the reference is global. It lives as
/// long as the process.
fn loadReference() !*const Reference {
    if (loaded == null) loaded = try .init(std.heap.page_allocator);
    return &loaded.?;
}

/// Section 3.11 of the core specification, one step for each definition. It
/// favors the wording of the definitions over speed.
const Reference = struct {
    /// Canonical_Combining_Class of every code point.
    classes: []const u8,
    /// Decomposition_Mapping, and the full decomposition of each Hangul
    /// syllable.
    mappings: std.AutoHashMapUnmanaged(u21, Decomposition),
    /// The primary composites (D114) by their full canonical decomposition.
    composites: std.AutoHashMapUnmanaged(Key, u21),

    // The code points of UnicodeData.txt, for the generators.
    marks: []const u21,
    primary: []const u21,
    excluded: []const u21,
    singletons: []const u21,
    compatible: []const u21,

    const Kind = enum { canonical, compatible };
    const Decomposition = struct { kind: Kind, to: []const u21 };
    /// No canonical decomposition is longer than 4. The rest is `no_cp`.
    const Key = [4]u21;
    const no_cp = 0x110000;

    fn init(gpa: Allocator) !Reference {
        // Never freed: see `loadReference`.
        const arena = try gpa.create(std.heap.ArenaAllocator);
        arena.* = .init(gpa);
        const allocator = arena.allocator();

        const classes = try filled(u8, allocator, 0);
        var self: Reference = .{
            .classes = classes,
            .mappings = .empty,
            .composites = .empty,
            .marks = &.{},
            .primary = &.{},
            .excluded = &.{},
            .singletons = &.{},
            .compatible = &.{},
        };

        var marks: std.ArrayList(u21) = .empty;
        var canonical: std.ArrayList(u21) = .empty;
        var compatible: std.ArrayList(u21) = .empty;
        var entries: UnicodeData = .init;
        while (try entries.next()) |entry| {
            const cp = entry.first;
            // No range has a combining class or a decomposition.
            classes[cp] = try std.fmt.parseInt(u8, entry.fields[3], 10);
            if (classes[cp] != 0) try marks.append(allocator, cp);
            // `<tag>` starts a compatibility mapping.
            const kind: Kind = if (entry.fields[5].len == 0)
                continue
            else if (entry.fields[5][0] == '<') .compatible else .canonical;
            var to: std.ArrayList(u21) = .empty;
            var tokens = std.mem.tokenizeScalar(u8, entry.fields[5], ' ');
            while (tokens.next()) |token| {
                if (token[0] != '<') try to.append(allocator, try parseCodePoint(token));
            }
            try self.mappings.put(allocator, cp, .{ .kind = kind, .to = to.items });
            const list = if (kind == .canonical) &canonical else &compatible;
            try list.append(allocator, cp);
        }

        var is_excluded: std.AutoHashMapUnmanaged(u21, void) = .empty;
        var lines: Records = .init(@embedFile("CompositionExclusions.txt"), .data);
        while (try lines.next()) |line| {
            for (line.first..@as(usize, line.last) + 1) |cp| {
                try is_excluded.put(allocator, @intCast(cp), {});
            }
        }

        var primary: std.ArrayList(u21) = .empty;
        var excluded: std.ArrayList(u21) = .empty;
        var singletons: std.ArrayList(u21) = .empty;
        for (canonical.items) |cp| {
            const to = self.mappings.get(cp).?.to;
            // D110, then D111 and D112, then D114.
            if (to.len == 1) {
                try singletons.append(allocator, cp);
            } else if (classes[cp] != 0 or classes[to[0]] != 0 or is_excluded.contains(cp)) {
                try excluded.append(allocator, cp);
            } else {
                try primary.append(allocator, cp);
                try self.composites.put(allocator, (try self.key(allocator, &.{cp})).?, cp);
            }
        }

        // Section 3.12: syllables count through the trailing consonants, then
        // the vowels, then the leading consonants. All are primary composites.
        var syllable: u21 = 0xAC00;
        for (0x1100..0x1113) |leading| {
            for (0x1161..0x1176) |vowel| {
                for (0x11A7..0x11C3) |trailing| {
                    const jamo = [_]u21{ @intCast(leading), @intCast(vowel), @intCast(trailing) };
                    // U+11A7 stands for no trailing consonant.
                    const to = try allocator.dupe(u21, jamo[0..if (trailing == 0x11A7) 2 else 3]);
                    try self.mappings.put(allocator, syllable, .{ .kind = .canonical, .to = to });
                    try self.composites.put(allocator, (try self.key(allocator, to)).?, syllable);
                    syllable += 1;
                }
            }
        }
        std.debug.assert(syllable == 0xD7A4);

        self.marks = marks.items;
        self.primary = primary.items;
        self.excluded = excluded.items;
        self.singletons = singletons.items;
        self.compatible = compatible.items;
        return self;
    }

    /// D118 to D121.
    fn normalized(
        self: *const Reference,
        allocator: Allocator,
        form: normalize.Form,
        input: []const u21,
    ) ![]const u21 {
        const kind: Kind = switch (form) {
            .nfd, .nfc => .canonical,
            .nfkd, .nfkc => .compatible,
        };
        var out: std.ArrayList(u21) = .empty;
        for (input) |cp| try self.decompose(allocator, &out, cp, kind);
        self.order(out.items);
        switch (form) {
            .nfd, .nfkd => {},
            .nfc, .nfkc => try self.compose(allocator, &out),
        }
        return out.items;
    }

    /// Append the full decomposition of `cp`, before canonical ordering.
    fn decompose(
        self: *const Reference,
        allocator: Allocator,
        out: *std.ArrayList(u21),
        cp: u21,
        kind: Kind,
    ) !void {
        const mapping = self.mappings.get(cp);
        if (mapping == null or (mapping.?.kind == .compatible and kind == .canonical)) {
            return out.append(allocator, cp);
        }
        for (mapping.?.to) |part| try self.decompose(allocator, out, part, kind);
    }

    /// D108 and D109: exchange reorderable pairs until there are none.
    fn order(self: *const Reference, items: []u21) void {
        var exchanged = true;
        while (exchanged) {
            exchanged = false;
            var index: usize = 1;
            while (index < items.len) : (index += 1) {
                const a = self.classes[items[index - 1]];
                const b = self.classes[items[index]];
                if (a > b and b > 0) {
                    std.mem.swap(u21, &items[index - 1], &items[index]);
                    exchanged = true;
                }
            }
        }
    }

    /// D117.
    fn compose(self: *const Reference, allocator: Allocator, out: *std.ArrayList(u21)) !void {
        var index: usize = 1;
        while (index < out.items.len) {
            // R1: the last starter before C.
            var starter: ?usize = index;
            while (starter) |position| {
                starter = std.math.sub(usize, position, 1) catch null;
                if (starter != null and self.classes[out.items[starter.?]] == 0) break;
            }
            // R2: replace L, and delete C.
            if (starter) |position| {
                const c = out.items[index];
                if (!self.isBlocked(out.items[position + 1 .. index], c)) {
                    const pair = [_]u21{ out.items[position], c };
                    if (try self.key(allocator, &pair)) |decomposed| {
                        if (self.composites.get(decomposed)) |composite| {
                            out.items[position] = composite;
                            _ = out.orderedRemove(index);
                            continue;
                        }
                    }
                }
            }
            index += 1;
        }
    }

    /// D115: `between` holds the characters between the starter and `c`.
    fn isBlocked(self: *const Reference, between: []const u21, c: u21) bool {
        for (between) |b| {
            const class = self.classes[b];
            if (class == 0 or class >= self.classes[c]) return true;
        }
        return false;
    }

    /// Two sequences are canonically equivalent when their full canonical
    /// decompositions are identical (D70). Null when it is too long to be that
    /// of a primary composite.
    fn key(self: *const Reference, allocator: Allocator, sequence: []const u21) !?Key {
        var out: std.ArrayList(u21) = .empty;
        defer out.deinit(allocator);
        for (sequence) |cp| try self.decompose(allocator, &out, cp, .canonical);
        self.order(out.items);
        var result: Key = @splat(no_cp);
        if (out.items.len > result.len) return null;
        @memcpy(result[0..out.items.len], out.items);
        return result;
    }
};
