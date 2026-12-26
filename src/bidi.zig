//! The Unicode Bidirectional Algorithm from UAX #9.
//!
//! `resolve` finds the embedding level of every code point of a paragraph.
//! After the caller breaks the paragraph into lines, `reorder` finds the visual
//! order of each. Neither allocates: the caller supplies every buffer, as long
//! as the input, and can use it again. Both take time linear in the input.
//!
//! Rules L3 (combining marks) and L4 (mirrored glyphs) belong to rendering.
//! `isMirrored` and `mirror` expose the data L4 needs.

const std = @import("std");
const assert = std.debug.assert;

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

/// BD2: the deepest explicit embedding level.
const max_depth = 125;

/// The Bidi_Class property of `cp`.
pub fn class(cp: u21) Class {
    return classOf(tables.bidi.get(cp));
}

/// The value of `tables.bidi`: a class, or a paired bracket, whose class is ON.
fn classOf(code: u8) Class {
    return if (code < tables.first_bracket) @fromBackingInt(@intCast(code)) else .ON;
}

/// True for the characters rule X9 removes: explicit formatting other than
/// isolates, and boundary neutrals such as the joiners.
pub fn isRemoved(cp: u21) bool {
    return isRemovedClass(class(cp));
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

/// The paragraph level rules P2 and P3 pick for `input`.
pub fn paragraphLevel(input: []const u21) u8 {
    var isolates: usize = 0;
    for (input) |cp| switch (class(cp)) {
        .LRI, .RLI, .FSI => isolates += 1,
        .PDI => isolates -|= 1,
        .L => if (isolates == 0) return 0,
        .R, .AL => if (isolates == 0) return 1,
        else => {},
    };
    return 0;
}

/// The memory `resolve` works in for one code point. Its contents mean nothing
/// before and after.
pub const Scratch = struct {
    /// The position in the input.
    index: u32,
    /// For an isolate initiator the position of its PDI in the characters that
    /// X9 keeps, and for an opening bracket that of its closing one in the
    /// sequence.
    partner: u32,
    /// Not about this character. First these are the stack of open isolates,
    /// then the characters of the sequence at hand.
    list: u32,
    original: Class,
    /// The class that the rules change.
    current: Class,
    /// From `tables.bidi`.
    code: u8,
    level: u8,
    visited: bool,

    const none = std.math.maxInt(u32);
};

/// Resolve the level of every code point of one paragraph, before the line
/// rules, and return the level of the paragraph, 0 or 1.
///
/// Splitting text into paragraphs (rule P1) is up to the caller, so a paragraph
/// separator belongs at the end of `input`. `scratch` and `levels` must be as
/// long as `input`. A code point that rule X9 removes gets the level of the
/// character before it, so it does not divide a run.
pub fn resolve(
    input: []const u21,
    direction: Direction,
    scratch: []Scratch,
    levels: []u8,
) u8 {
    assert(scratch.len == input.len);
    assert(levels.len == input.len);
    assert(input.len < Scratch.none);

    const paragraph_level: u8 = switch (direction) {
        .ltr => 0,
        .rtl => 1,
        .auto => paragraphLevel(input),
    };
    var raised = paragraph_level != 0;
    for (input, scratch, 0..) |cp, *char, index| {
        const code = tables.bidi.get(cp);
        const original = classOf(code);
        raised = raised or raises(original);
        char.* = .{
            .index = @intCast(index),
            .partner = Scratch.none,
            .list = undefined,
            .original = original,
            .current = original,
            .code = code,
            .level = paragraph_level,
            .visited = false,
        };
    }
    if (!raised) {
        @memset(levels, 0);
        return 0;
    }

    matchIsolates(scratch);
    resolveExplicit(scratch, paragraph_level);
    // X9. The characters that stay keep their positions in the input.
    var kept: usize = 0;
    for (scratch) |char| {
        if (isRemovedClass(char.original)) {
            levels[char.index] = removed_level;
            continue;
        }
        scratch[kept] = char;
        kept += 1;
    }
    resolveSequences(scratch[0..kept], paragraph_level, levels);

    var previous = paragraph_level;
    for (levels) |*level| {
        if (level.* == removed_level) level.* = previous;
        previous = level.*;
    }
    return paragraph_level;
}

/// No level: they end at `max_depth + 1`.
const removed_level = std.math.maxInt(u8);

/// Apply the line rules L1 and L2 to one line of a paragraph.
///
/// `line` is part of the paragraph, and `levels` the same part of what
/// `resolve` gave. L1 sets the level of white space at the end of the line and
/// before separators to `paragraph_level`, so copy the levels first if the line
/// may still end elsewhere. `order` gets the visual order, left to right, as
/// indexes into `line`. All three have the same length.
///
/// The order has every code point. To leave out those of rule X9, skip the ones
/// that `isRemoved` names.
pub fn reorder(line: []const u21, paragraph_level: u8, levels: []u8, order: []usize) void {
    assert(levels.len == line.len);
    assert(order.len == line.len);

    resetWhitespace(line, paragraph_level, levels);

    var highest: u8 = 0;
    var lowest_odd: u8 = removed_level;
    for (levels, order, 0..) |level, *position, index| {
        position.* = index;
        highest = @max(highest, level);
        if (level % 2 == 1) lowest_odd = @min(lowest_odd, level);
    }
    // L2. Reversing whole runs leaves the ends of the longer runs around them
    // in place, so `levels` can stay in logical order.
    while (highest >= lowest_odd) : (highest -= 1) {
        var index: usize = 0;
        while (index < levels.len) {
            const start = index;
            while (index < levels.len and levels[index] >= highest) index += 1;
            std.mem.reverse(usize, order[start..index]);
            if (index < levels.len) index += 1;
        }
    }
}

/// L1.
fn resetWhitespace(line: []const u21, paragraph_level: u8, levels: []u8) void {
    var reset = true;
    // Where the character after this one starts, or what X9 removes before it.
    var next = line.len;
    var index = line.len;
    while (index > 0) {
        index -= 1;
        const value = class(line[index]);
        if (isRemovedClass(value)) continue;
        // Removed characters join the white space only if it goes on after them.
        // The others stay with the text on their other side.
        const end = if (reset) next else index + 1;
        switch (value) {
            .B, .S => reset = true,
            .WS, .LRI, .RLI, .FSI, .PDI => {},
            else => reset = false,
        }
        if (reset) @memset(levels[index..end], paragraph_level);
        next = index;
    }
}

/// BD9, and X5c: a strong character decides only for the innermost isolate.
/// Partners are positions among the characters that X9 keeps.
fn matchIsolates(chars: []Scratch) void {
    var depth: usize = 0;
    var kept: u32 = 0;
    for (chars, 0..) |char, index| {
        switch (char.original) {
            .LRI, .RLI, .FSI => {
                chars[depth].list = @intCast(index);
                depth += 1;
            },
            .PDI => if (depth > 0) {
                depth -= 1;
                chars[chars[depth].list].partner = kept;
            },
            .L, .R, .AL => if (depth > 0) {
                const open = &chars[chars[depth - 1].list];
                if (open.current == .FSI) {
                    open.current = if (char.original == .L) .LRI else .RLI;
                }
            },
            .B => depth = 0,
            else => {},
        }
        kept += @intFromBool(!isRemovedClass(char.original));
    }
}

const Status = struct { level: u8, override: ?Class, isolate: bool };

/// X1-X8: the explicit level of each character, and the class an override gives
/// it. An FSI without a strong character acts as LRI.
fn resolveExplicit(chars: []Scratch, paragraph_level: u8) void {
    // Levels only grow up the stack, so `max_depth` bounds its height.
    var stack: [max_depth + 1]Status = undefined;
    stack[0] = .{ .level = paragraph_level, .override = null, .isolate = false };
    var top: usize = 0;
    var isolates: usize = 0;
    var overflow_isolates: usize = 0;
    var overflow_embeddings: usize = 0;
    for (chars) |*char| {
        const initiator = char.current;
        switch (initiator) {
            // X8.
            .B => {
                top = 0;
                isolates = 0;
                overflow_isolates = 0;
                overflow_embeddings = 0;
            },
            // X7.
            .PDF => if (overflow_isolates > 0) {
                // The PDF is inside an isolate that has no status.
            } else if (overflow_embeddings > 0) {
                overflow_embeddings -= 1;
            } else if (top > 0 and !stack[top].isolate) {
                top -= 1;
            },
            // X6a. A PDI belongs to the text around its isolate.
            .PDI => if (overflow_isolates > 0) {
                overflow_isolates -= 1;
            } else if (isolates > 0) {
                overflow_embeddings = 0;
                while (!stack[top].isolate) top -= 1;
                top -= 1;
                isolates -= 1;
            },
            else => {},
        }

        const status = stack[top];
        char.level = status.level;
        char.current = status.override orelse initiator;

        // X2-X5c: the next odd level, or the next even one.
        const next = switch (initiator) {
            .RLE, .RLO, .RLI => (status.level + 1) | 1,
            .LRE, .LRO, .LRI, .FSI => (status.level + 2) & ~@as(u8, 1),
            else => continue,
        };
        const isolate = isIsolate(initiator);
        if (next <= max_depth and overflow_isolates == 0 and overflow_embeddings == 0) {
            top += 1;
            stack[top] = .{
                .level = next,
                .override = switch (initiator) {
                    .RLO => .R,
                    .LRO => .L,
                    else => null,
                },
                .isolate = isolate,
            };
            isolates += @intFromBool(isolate);
        } else if (isolate) {
            overflow_isolates += 1;
        } else if (overflow_isolates == 0) {
            overflow_embeddings += 1;
        }
    }
}

/// An isolating run sequence. Its characters need not be neighbors, so the
/// `list` fields hold where they are.
const Sequence = struct {
    chars: []Scratch,
    len: usize,

    fn at(self: Sequence, position: usize) *Scratch {
        assert(position < self.len);
        return &self.chars[self.chars[position].list];
    }
};

/// X10: finds the isolating run sequences of BD13 and applies W1-I2 to each.
/// The explicit levels stay until every sequence has read its neighbors.
fn resolveSequences(chars: []Scratch, paragraph_level: u8, levels: []u8) void {
    for (0..chars.len) |first| {
        if (chars[first].visited) continue;
        const level = chars[first].level;
        var sequence: Sequence = .{ .chars = chars, .len = 0 };
        var index = first;
        while (index < chars.len and chars[index].level == level) {
            const char = &chars[index];
            assert(!char.visited);
            char.visited = true;
            chars[sequence.len].list = @intCast(index);
            sequence.len += 1;
            index += 1;
            // At the end of a level run, an initiator goes on with its PDI.
            const ends = index < chars.len and chars[index].level != level;
            if (ends and char.partner != Scratch.none) index = char.partner;
        }

        const before = if (first == 0) paragraph_level else chars[first - 1].level;
        // An initiator that ends its sequence has no PDI.
        const after = if (index == chars.len or isIsolate(chars[index - 1].original))
            paragraph_level
        else
            chars[index].level;
        const embedding = directionOf(level);
        const sos = directionOf(@max(level, before));
        const eos = directionOf(@max(level, after));
        resolveWeak(sequence, sos);
        resolveBrackets(sequence, sos, embedding);
        resolveNeutrals(sequence, sos, eos, embedding);
        for (0..sequence.len) |position| {
            const char = sequence.at(position);
            levels[char.index] = implicitLevel(level, char.current);
        }
    }
}

/// W1-W7. Where W1 makes a mark after an isolate ON it takes the class of the
/// isolate, because N1 takes every class without a direction as a neutral.
fn resolveWeak(sequence: Sequence, sos: Class) void {
    // W1-W3. W2 needs AL, so remember it before W3 replaces it.
    var previous = sos;
    var last_strong = sos;
    for (0..sequence.len) |position| {
        const char = sequence.at(position);
        if (char.current == .NSM) char.current = previous;
        const value = char.current;
        previous = value;
        switch (value) {
            .L, .R => last_strong = value,
            .AL => {
                last_strong = value;
                char.current = .R;
            },
            .EN => if (last_strong == .AL) {
                char.current = .AN;
            },
            else => {},
        }
    }
    // W4: a single separator between two numbers of one kind.
    for (1..@max(sequence.len, 2) - 1) |position| {
        const char = sequence.at(position);
        if (char.current != .ES and char.current != .CS) continue;
        const left = sequence.at(position - 1).current;
        if (left != sequence.at(position + 1).current) continue;
        if (left == .EN or (left == .AN and char.current == .CS)) char.current = left;
    }
    resolveTerminators(sequence);
    // W6, W7.
    last_strong = sos;
    for (0..sequence.len) |position| {
        const char = sequence.at(position);
        switch (char.current) {
            .ES, .ET, .CS => char.current = .ON,
            .L, .R => last_strong = char.current,
            .EN => if (last_strong == .L) {
                char.current = .L;
            },
            else => {},
        }
    }
}

/// W5: a run of terminators next to a European number joins it.
fn resolveTerminators(sequence: Sequence) void {
    var position: usize = 0;
    while (position < sequence.len) : (position += 1) {
        const start = position;
        while (position < sequence.len and sequence.at(position).current == .ET) position += 1;
        if (position == start) continue;
        const joins = (start > 0 and sequence.at(start - 1).current == .EN) or
            (position < sequence.len and sequence.at(position).current == .EN);
        if (!joins) continue;
        for (start..position) |terminator| sequence.at(terminator).current = .EN;
    }
}

/// BD16. The closing bracket of each pair goes into `partner` of the opening
/// one, so N0 sees the pairs in the order of their opening brackets.
fn matchBrackets(sequence: Sequence) enum { matched, overflow } {
    var stack: [63]u32 = undefined;
    var depth: usize = 0;
    for (0..sequence.len) |position| {
        const char = sequence.at(position);
        if (char.current != .ON or char.code < tables.first_bracket) continue;
        // The codes of a pair differ in bit 0, which the closing one has.
        if (char.code % 2 == 0) {
            if (depth == stack.len) return .overflow;
            stack[depth] = @intCast(position);
            depth += 1;
            continue;
        }
        var index = depth;
        while (index > 0) {
            index -= 1;
            const open = sequence.at(stack[index]);
            if (open.code + 1 != char.code) continue;
            open.partner = @intCast(position);
            depth = index;
            break;
        }
    }
    return .matched;
}

/// N0. Pairs nest at most as deep as the stack of BD16, which bounds how often
/// this reads a character.
fn resolveBrackets(sequence: Sequence, sos: Class, embedding: Class) void {
    // With no room left on the stack, the whole sequence has no pairs.
    if (matchBrackets(sequence) == .overflow) return;
    var preceding = sos;
    for (0..sequence.len) |position| {
        const char = sequence.at(position);
        defer preceding = strongType(char.current) orelse preceding;
        if (char.code < tables.first_bracket or char.partner == Scratch.none) continue;

        const close = char.partner;
        // Without a strong type inside, N1 and N2 resolve the brackets. The
        // opposite direction needs the same direction before the pair.
        var direction: ?Class = null;
        for (position + 1..close) |inner| {
            const strong = strongType(sequence.at(inner).current) orelse continue;
            direction = if (strong == embedding) embedding else preceding;
            if (strong == embedding) break;
        }
        const resolved = direction orelse continue;
        for ([_]usize{ position, close }) |bracket| {
            sequence.at(bracket).current = resolved;
            // The marks on a bracket follow it, by their class before W1 and
            // before any override.
            for (bracket + 1..sequence.len) |mark| {
                if (sequence.at(mark).original != .NSM) break;
                sequence.at(mark).current = resolved;
            }
        }
    }
}

/// N1 and N2: a run of neutrals takes the direction on both of its sides, or
/// the embedding direction when they differ.
fn resolveNeutrals(sequence: Sequence, sos: Class, eos: Class, embedding: Class) void {
    var before = sos;
    var start: usize = 0;
    for (0..sequence.len + 1) |position| {
        const after = if (position == sequence.len)
            eos
        else
            strongType(sequence.at(position).current) orelse continue;
        const direction = if (before == after) before else embedding;
        for (start..position) |neutral| sequence.at(neutral).current = direction;
        before = after;
        start = position + 1;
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

/// The direction of a level, which X10 gives to `sos` and `eos`.
fn directionOf(level: u8) Class {
    return if (level % 2 == 0) .L else .R;
}

fn isRemovedClass(value: Class) bool {
    return switch (value) {
        .RLE, .LRE, .RLO, .LRO, .PDF, .BN => true,
        else => false,
    };
}

fn isIsolate(value: Class) bool {
    return switch (value) {
        .LRI, .RLI, .FSI => true,
        else => false,
    };
}

/// Without one of these, every character of a left-to-right paragraph is on
/// level 0.
fn raises(value: Class) bool {
    return switch (value) {
        .R, .AL, .AN, .LRE, .LRO, .RLE, .RLO, .LRI, .RLI, .FSI => true,
        else => false,
    };
}

const testing = std.testing;

test "mirrored glyphs" {
    try testing.expect(isMirrored('('));
    try testing.expectEqual(')', mirror('('));
    try testing.expectEqual(null, mirror('a'));
}
