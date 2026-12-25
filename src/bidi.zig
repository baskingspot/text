//! The Unicode Bidirectional Algorithm from UAX #9.
//!
//! `resolve` runs one paragraph and returns the resolved embedding level of
//! every code point plus the visual order of the characters that survive rule
//! X9. The caller chooses the paragraph direction or asks for the automatic
//! direction from rules P2 and P3.
//!
//! Rules L3 (combining marks) and L4 (mirrored glyphs) belong to rendering.
//! `isMirrored` and `mirror` expose the data L4 needs.

const std = @import("std");
const Allocator = std.mem.Allocator;

const table = @import("table.zig");
const tables = @import("tables.zig");

/// The Bidi_Class property.
pub const Class = tables.BidiClass;

/// The paragraph direction.
pub const Direction = enum {
    /// Rules P2 and P3: the first strong character decides.
    auto,
    /// Left-to-right, embedding level 0.
    ltr,
    /// Right-to-left, embedding level 1.
    rtl,
};

/// One resolved paragraph. The caller frees `levels` and `order` with
/// `deinit`.
pub const Resolved = struct {
    /// The paragraph embedding level, 0 or 1.
    paragraph_level: u8,
    /// The resolved level of each input code point. Code points removed by
    /// rule X9 keep the level the explicit phase gave them and are absent
    /// from `order`.
    levels: []u8,
    /// The visual order, left to right, as indexes into the input.
    order: []usize,

    pub fn deinit(self: Resolved, allocator: Allocator) void {
        allocator.free(self.levels);
        allocator.free(self.order);
    }
};

/// BD2: the deepest explicit embedding level.
const max_depth = 125;

/// A character that rule X9 keeps.
const Char = struct {
    /// Its position in the input.
    index: usize,
    /// Its Bidi_Class.
    original: Class,
    /// The class after an override.
    class: Class,
    /// The explicit embedding level.
    level: u8,
};

/// The Bidi_Class property of `cp`.
pub fn class(cp: u21) Class {
    return @fromBackingInt(tables.bidi_class.get(cp));
}

/// The Bidi_Mirrored property. A renderer mirrors the glyph when this is true
/// and the resolved direction is right-to-left.
pub fn isMirrored(cp: u21) bool {
    return tables.bidi_mirrored.contains(cp);
}

/// The mirrored glyph for `cp`, when `BidiMirroring.txt` names one.
pub fn mirror(cp: u21) ?u21 {
    const row = table.find(2, &tables.mirrors, cp) orelse return null;
    return row[1];
}

/// The paragraph level rules P2 and P3 would pick for `input`.
pub fn paragraphLevel(input: []const u21) u8 {
    return firstStrongLevel(input, .paragraph);
}

/// P2 and P3 for a paragraph, or for the text after an FSI up to its PDI.
fn firstStrongLevel(input: []const u21, scope: enum { paragraph, isolate }) u8 {
    var isolate_depth: usize = 0;
    for (input) |cp| {
        switch (class(cp)) {
            .LRI, .RLI, .FSI => isolate_depth += 1,
            .PDI => if (isolate_depth > 0) {
                isolate_depth -= 1;
            } else if (scope == .isolate) return 0,
            .L => if (isolate_depth == 0) return 0,
            .R, .AL => if (isolate_depth == 0) return 1,
            else => {},
        }
    }
    return 0;
}

/// Resolve one paragraph. Splitting text into paragraphs (rule P1) is up to the
/// caller, so a paragraph separator belongs at the end of `input`. The caller
/// frees the result with `deinit`.
pub fn resolve(
    allocator: Allocator,
    input: []const u21,
    direction: Direction,
) !Resolved {
    const paragraph_level: u8 = switch (direction) {
        .ltr => 0,
        .rtl => 1,
        .auto => paragraphLevel(input),
    };

    const levels = try allocator.alloc(u8, input.len);
    errdefer allocator.free(levels);

    var arena: std.heap.ArenaAllocator = .init(allocator);
    defer arena.deinit();
    const scratch = arena.allocator();

    const buffer = try scratch.alloc(Char, input.len);
    const chars = resolveExplicit(input, paragraph_level, levels, buffer);
    try resolveSequences(scratch, input, chars, paragraph_level, levels);
    resetWhitespaceLevels(chars, paragraph_level, levels);

    const order = try allocator.alloc(usize, chars.len);
    for (order, chars) |*entry, char| entry.* = char.index;
    reorder(order, levels);

    return .{
        .paragraph_level = paragraph_level,
        .levels = levels,
        .order = order,
    };
}

/// X1-X9: writes the explicit level of every character to `levels`, and
/// returns the characters that X9 keeps, stored in `buffer`.
fn resolveExplicit(
    input: []const u21,
    paragraph_level: u8,
    levels: []u8,
    buffer: []Char,
) []const Char {
    const Status = struct { level: u8, override: ?Class = null, isolate: bool = false };
    // Levels only grow up the stack, so `max_depth` bounds its height.
    var stack_buffer: [max_depth + 1]Status = undefined;
    var stack: std.ArrayList(Status) = .initBuffer(&stack_buffer);
    stack.appendAssumeCapacity(.{ .level = paragraph_level });
    var overflow_isolates: usize = 0;
    var overflow_embeddings: usize = 0;
    var valid_isolates: usize = 0;

    var chars: std.ArrayList(Char) = .initBuffer(buffer);
    for (input, levels, 0..) |cp, *level, index| {
        const original = class(cp);
        switch (original) {
            // X6a. A PDI belongs to the text around its isolate.
            .PDI => if (overflow_isolates > 0) {
                overflow_isolates -= 1;
            } else if (valid_isolates > 0) {
                overflow_embeddings = 0;
                while (!stack.pop().?.isolate) {}
                valid_isolates -= 1;
            },
            // X8.
            .B => {
                stack.shrinkRetainingCapacity(1);
                overflow_isolates = 0;
                overflow_embeddings = 0;
                valid_isolates = 0;
            },
            else => {},
        }

        const status = stack.getLast();
        level.* = status.level;
        if (!isRemoved(original)) chars.appendAssumeCapacity(.{
            .index = index,
            .original = original,
            .class = status.override orelse original,
            .level = status.level,
        });

        switch (original) {
            // X2-X5c.
            .RLE, .LRE, .RLO, .LRO, .RLI, .LRI, .FSI => {
                const isolate = isIsolateInitiator(original);
                const overflowed = overflow_isolates > 0 or overflow_embeddings > 0;
                const rtl = switch (original) {
                    .RLE, .RLO, .RLI => true,
                    .FSI => !overflowed and firstStrongLevel(input[index + 1 ..], .isolate) == 1,
                    else => false,
                };
                // The next odd level, or the next even one.
                const next = if (rtl) (status.level + 1) | 1 else (status.level + 2) & ~@as(u8, 1);
                if (!overflowed and next <= max_depth) {
                    stack.appendAssumeCapacity(.{
                        .level = next,
                        .override = switch (original) {
                            .RLO => .R,
                            .LRO => .L,
                            else => null,
                        },
                        .isolate = isolate,
                    });
                    if (isolate) valid_isolates += 1;
                } else if (isolate) {
                    overflow_isolates += 1;
                } else if (overflow_isolates == 0) {
                    overflow_embeddings += 1;
                }
            },
            // X7.
            .PDF => if (overflow_isolates > 0) {
                // The PDF is inside an isolate that has no status.
            } else if (overflow_embeddings > 0) {
                overflow_embeddings -= 1;
            } else if (stack.items.len > 1 and !status.isolate) {
                _ = stack.pop();
            },
            else => {},
        }
    }
    return chars.items;
}

/// X10: finds the isolating run sequences of BD13 and applies W1-I2 to each.
fn resolveSequences(
    scratch: Allocator,
    input: []const u21,
    chars: []const Char,
    paragraph_level: u8,
    levels: []u8,
) !void {
    // The rules can change nothing when every direction is left-to-right.
    for (chars) |char| {
        if (char.level % 2 == 1) break;
        switch (char.class) {
            .R, .AL, .AN => break,
            else => {},
        }
    } else return;

    // The character that follows each one in its sequence, or `chars.len`.
    const next = try scratch.alloc(usize, chars.len);
    @memset(next, chars.len);
    const continues = try scratch.alloc(bool, chars.len);
    @memset(continues, false);

    // BD9: the isolate initiators that wait for a PDI.
    var initiators: std.ArrayList(usize) = .empty;
    for (chars, 0..) |char, index| {
        if (index > 0 and chars[index - 1].level == char.level) {
            next[index - 1] = index;
            continues[index] = true;
        }
        switch (char.original) {
            .LRI, .RLI, .FSI => try initiators.append(scratch, index),
            .PDI => if (initiators.pop()) |initiator| {
                // An isolate with no text or no level of its own is in one
                // level run with its PDI.
                if (next[initiator] == chars.len) {
                    next[initiator] = index;
                    continues[index] = true;
                }
            },
            .B => initiators.clearRetainingCapacity(),
            else => {},
        }
    }

    var sequence: std.ArrayList(usize) = try .initCapacity(scratch, chars.len);
    const types_buffer = try scratch.alloc(Class, chars.len);
    var pairs: std.ArrayList(BracketPair) = .empty;
    for (0..chars.len) |first| {
        if (continues[first]) continue;
        sequence.clearRetainingCapacity();
        var last = first;
        sequence.appendAssumeCapacity(first);
        while (next[last] != chars.len) {
            last = next[last];
            sequence.appendAssumeCapacity(last);
        }

        const level = chars[first].level;
        const before = if (first == 0) paragraph_level else chars[first - 1].level;
        // An initiator that ends its sequence has no PDI.
        const after = if (last + 1 == chars.len or isIsolateInitiator(chars[last].original))
            paragraph_level
        else
            chars[last + 1].level;
        const sos = directionOf(@max(level, before));
        const eos = directionOf(@max(level, after));

        const types = types_buffer[0..sequence.items.len];
        for (sequence.items, types) |position, *value| value.* = chars[position].class;

        resolveWeak(types, sos, eos);
        try findBracketPairs(scratch, types, input, chars, sequence.items, &pairs);
        resolveBrackets(types, chars, sequence.items, pairs.items, sos, directionOf(level));
        resolveNeutrals(types, sos, eos, directionOf(level));
        for (sequence.items, types) |position, value| {
            levels[chars[position].index] = implicitLevel(level, value);
        }
    }
}

/// W1-W7. Where W1 and W6 change a type to ON it stays as it is, because N1
/// takes every type without a direction as a neutral.
fn resolveWeak(types: []Class, sos: Class, eos: Class) void {
    // W1: NSM takes the type of the previous character.
    var previous = sos;
    for (types) |*value| {
        if (value.* == .NSM) value.* = previous;
        previous = value.*;
    }

    // W2: EN becomes AN when the previous strong type is AL.
    var last_strong: Class = sos;
    for (types) |*value| {
        switch (value.*) {
            .L, .R, .AL => last_strong = value.*,
            .EN => if (last_strong == .AL) {
                value.* = .AN;
            },
            else => {},
        }
    }

    // W3: AL becomes R.
    for (types) |*value| {
        if (value.* == .AL) value.* = .R;
    }

    // W4: ES between EN, CS between EN or AN.
    var index: usize = 1;
    while (index + 1 < types.len) : (index += 1) {
        if (types[index] == .ES and types[index - 1] == .EN and types[index + 1] == .EN) {
            types[index] = .EN;
        } else if (types[index] == .CS) {
            if (types[index - 1] == .EN and types[index + 1] == .EN) {
                types[index] = .EN;
            } else if (types[index - 1] == .AN and types[index + 1] == .AN) {
                types[index] = .AN;
            }
        }
    }

    // W5: a run of ET adjacent to EN becomes EN.
    index = 0;
    while (index < types.len) {
        if (types[index] != .ET) {
            index += 1;
            continue;
        }
        var end = index;
        while (end < types.len and types[end] == .ET) : (end += 1) {}
        const before = if (index == 0) sos else types[index - 1];
        const after = if (end == types.len) eos else types[end];
        if (before == .EN or after == .EN) {
            for (types[index..end]) |*value| value.* = .EN;
        }
        index = end;
    }

    // W7: EN becomes L when the previous strong type is L.
    last_strong = sos;
    for (types) |*value| {
        switch (value.*) {
            .L, .R => last_strong = value.*,
            .EN => if (last_strong == .L) {
                value.* = .L;
            },
            else => {},
        }
    }
}

const BracketPair = struct {
    open: usize,
    close: usize,

    fn lessThan(_: void, a: BracketPair, b: BracketPair) bool {
        return a.open < b.open;
    }
};

/// BD16: the bracket pairs of a sequence, in the order of their opening
/// brackets.
fn findBracketPairs(
    scratch: Allocator,
    types: []const Class,
    input: []const u21,
    chars: []const Char,
    sequence: []const usize,
    pairs: *std.ArrayList(BracketPair),
) !void {
    pairs.clearRetainingCapacity();
    // Pairs are named by their closing bracket.
    const Open = struct { index: usize, closing: u21 };
    var buffer: [63]Open = undefined;
    var stack: std.ArrayList(Open) = .initBuffer(&buffer);

    for (sequence, types, 0..) |position, value, index| {
        if (value != .ON) continue;
        const cp = input[chars[position].index];
        if (table.find(2, &tables.opening_brackets, cp)) |row| {
            stack.appendBounded(.{ .index = index, .closing = row[1] }) catch {
                // With no room left the whole sequence has no pairs.
                pairs.clearRetainingCapacity();
                return;
            };
        } else if (table.find(2, &tables.closing_brackets, cp)) |row| {
            var depth = stack.items.len;
            while (depth > 0) {
                depth -= 1;
                const open = stack.items[depth];
                if (open.closing != row[1]) continue;
                try pairs.append(scratch, .{ .open = open.index, .close = index });
                stack.shrinkRetainingCapacity(depth);
                break;
            }
        }
    }
    std.mem.sort(BracketPair, pairs.items, {}, BracketPair.lessThan);
}

/// N0.
fn resolveBrackets(
    types: []Class,
    chars: []const Char,
    sequence: []const usize,
    pairs: []const BracketPair,
    sos: Class,
    embedding: Class,
) void {
    for (pairs) |pair| {
        // Without a strong type inside, N1 and N2 resolve the brackets.
        var direction = for (types[pair.open + 1 .. pair.close]) |value| {
            if (strongType(value) == embedding) break embedding;
        } else for (types[pair.open + 1 .. pair.close]) |value| {
            if (strongType(value)) |opposite| break opposite;
        } else continue;
        if (direction != embedding) {
            // The opposite direction needs the same direction before the pair.
            var index = pair.open;
            const before = while (index > 0) {
                index -= 1;
                if (strongType(types[index])) |strong| break strong;
            } else sos;
            if (before != direction) direction = embedding;
        }

        for ([_]usize{ pair.open, pair.close }) |bracket| {
            types[bracket] = direction;
            // The marks on a bracket follow it, by their class before W1 and
            // before any override.
            var index = bracket + 1;
            while (index < types.len and chars[sequence[index]].original == .NSM) : (index += 1) {
                types[index] = direction;
            }
        }
    }
}

/// N1 and N2: a run of neutrals takes the direction on both of its sides, or
/// the embedding direction when they differ.
fn resolveNeutrals(types: []Class, sos: Class, eos: Class, embedding: Class) void {
    var before = sos;
    var index: usize = 0;
    while (index < types.len) {
        if (strongType(types[index])) |strong| {
            before = strong;
            index += 1;
            continue;
        }
        const start = index;
        const after = while (index < types.len) : (index += 1) {
            if (strongType(types[index])) |strong| break strong;
        } else eos;
        @memset(types[start..index], if (before == after) before else embedding);
    }
}

/// The direction a type counts as in N0 and N1, after the weak rules. A
/// number counts as R, and a neutral has none.
fn strongType(value: Class) ?Class {
    return switch (value) {
        .L => .L,
        .R, .EN, .AN => .R,
        else => null,
    };
}

/// I1 and I2.
fn implicitLevel(level: u8, value: Class) u8 {
    if (level % 2 == 1) return if (value == .R) level else level + 1;
    return switch (value) {
        .R => level + 1,
        .EN, .AN => level + 2,
        else => level,
    };
}

/// L1: separators, and the white space before them or at the end, take the
/// paragraph level.
fn resetWhitespaceLevels(chars: []const Char, paragraph_level: u8, levels: []u8) void {
    var reset = true;
    var index = chars.len;
    while (index > 0) {
        index -= 1;
        switch (chars[index].original) {
            .B, .S => reset = true,
            .WS, .LRI, .RLI, .FSI, .PDI => {},
            else => reset = false,
        }
        if (reset) levels[chars[index].index] = paragraph_level;
    }
}

/// L2. It stops at the lowest odd level, but the passes between that and
/// level 1 reverse the whole line an even number of times.
fn reorder(order: []usize, levels: []const u8) void {
    var level: u8 = 0;
    for (order) |position| level = @max(level, levels[position]);

    while (level > 0) : (level -= 1) {
        var index: usize = 0;
        while (index < order.len) {
            const start = index;
            while (index < order.len and levels[order[index]] >= level) index += 1;
            std.mem.reverse(usize, order[start..index]);
            if (index < order.len) index += 1;
        }
    }
}

/// The direction of a level, which X10 gives to `sos` and `eos`.
fn directionOf(level: u8) Class {
    return if (level % 2 == 0) .L else .R;
}

fn isRemoved(value: Class) bool {
    return switch (value) {
        .RLE, .LRE, .RLO, .LRO, .PDF, .BN => true,
        else => false,
    };
}

fn isIsolateInitiator(value: Class) bool {
    return switch (value) {
        .LRI, .RLI, .FSI => true,
        else => false,
    };
}

const testing = std.testing;

test "paragraph direction" {
    try testing.expectEqual(@as(u8, 0), paragraphLevel(&.{'a'}));
    try testing.expectEqual(@as(u8, 1), paragraphLevel(&.{0x05D0}));
    try testing.expectEqual(@as(u8, 0), paragraphLevel(&.{ 0x2067, 0x05D0, 0x2069 }));
}

test "a right-to-left paragraph reverses" {
    const resolved = try resolve(testing.allocator, &.{ 0x05D0, 0x05D1 }, .auto);
    defer resolved.deinit(testing.allocator);
    try testing.expectEqual(@as(u8, 1), resolved.paragraph_level);
    try testing.expectEqualSlices(u8, &.{ 1, 1 }, resolved.levels);
    try testing.expectEqualSlices(usize, &.{ 1, 0 }, resolved.order);
}

test "numbers in a right-to-left paragraph take two levels" {
    const resolved = try resolve(testing.allocator, &.{ 0x05D0, '1', '2' }, .rtl);
    defer resolved.deinit(testing.allocator);
    try testing.expectEqualSlices(u8, &.{ 1, 2, 2 }, resolved.levels);
    try testing.expectEqualSlices(usize, &.{ 1, 2, 0 }, resolved.order);
}

test "an isolate keeps its own direction" {
    const input = [_]u21{ 'a', 0x2067, 0x05D0, 0x2069, 'b' };
    const resolved = try resolve(testing.allocator, &input, .ltr);
    defer resolved.deinit(testing.allocator);
    try testing.expectEqualSlices(u8, &.{ 0, 0, 1, 0, 0 }, resolved.levels);
    try testing.expectEqualSlices(usize, &.{ 0, 1, 2, 3, 4 }, resolved.order);
}

test "X6a applies an active override to a PDI" {
    // RLO LRE a PDF PDI LRE b PDF PDF. As a neutral between two level 2 runs
    // the PDI would join them; the override makes it R.
    const input = [_]u21{ 0x202E, 0x202A, 'a', 0x202C, 0x2069, 0x202A, 'b', 0x202C, 0x202C };
    const resolved = try resolve(testing.allocator, &input, .ltr);
    defer resolved.deinit(testing.allocator);
    try testing.expectEqualSlices(usize, &.{ 6, 4, 2 }, resolved.order);
}

test "X8 ends every embedding, override, and isolate" {
    // B PDI a RLE a PDI b, alone and after formatting that is still open. 130
    // initiators pass the depth limit.
    const tail = [_]u21{ '\n', 0x2069, 'a', 0x202B, 'a', 0x2069, 'b' };
    const alone = try resolve(testing.allocator, &tail, .ltr);
    defer alone.deinit(testing.allocator);
    try testing.expectEqualSlices(u8, &.{ 0, 0, 0, 0, 2, 2, 2 }, alone.levels);

    inline for (.{ 0x202B, 0x202E, 0x2067 }) |initiator| inline for (.{ 1, 130 }) |count| {
        const open: [count]u21 = @splat(initiator);
        const resolved = try resolve(testing.allocator, &(open ++ tail), .ltr);
        defer resolved.deinit(testing.allocator);
        try testing.expectEqualSlices(u8, alone.levels, resolved.levels[count..]);
    };
}

test "mirrored glyphs" {
    try testing.expect(isMirrored('('));
    try testing.expectEqual(@as(?u21, ')'), mirror('('));
    try testing.expectEqual(@as(?u21, null), mirror('a'));
}
