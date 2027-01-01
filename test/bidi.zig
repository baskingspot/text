//! `text.bidi` compared with a second implementation of UAX #9.
//!
//! The reference below follows the annex's rules in its order and its words,
//! one function for each definition or rule. It is slow on purpose. It shares
//! only `bidi.class` with the package.

const std = @import("std");
const mem = std.mem;
const Allocator = mem.Allocator;
const testing = std.testing;

const text = @import("text");
const bidi = text.bidi;
const Class = bidi.Class;

const generate = @import("generate.zig");
const paragraphs = @import("paragraph.zig");
const Resolved = paragraphs.Resolved;

/// BD2.
const max_depth = 125;

const Character = struct {
    /// Position in the input.
    index: usize,
    cp: u21,
    /// The Bidi_Class property.
    original: Class,
    /// The type that the rules change.
    current: Class,
    /// Set by X1-X8.
    embedding_level: u8 = 0,
    /// Set by I1-I2 and L1.
    level: u8 = 0,
};

/// An isolating run sequence, with the characters of its level runs joined.
const Sequence = struct {
    characters: []const *Character,
    level: u8,
    sos: Class,
    eos: Class,
};

fn classify(arena: Allocator, input: []const u21) ![]Character {
    const paragraph = try arena.alloc(Character, input.len);
    for (paragraph, input, 0..) |*character, cp, index| {
        const class = bidi.class(cp);
        character.* = .{ .index = index, .cp = cp, .original = class, .current = class };
    }
    return paragraph;
}

fn paragraphLevel(arena: Allocator, input: []const u21) !u8 {
    return ruleP3(ruleP2(try classify(arena, input)));
}

/// P1-I2: the levels before the line rules, of the characters X9 keeps.
fn embed(arena: Allocator, input: []const u21, paragraph_level: u8) ![]Character {
    const paragraph = try classify(arena, input);
    ruleX1(paragraph, paragraph_level);
    const kept = try ruleX9(arena, paragraph);
    for (try ruleX10(arena, kept, paragraph_level)) |sequence| {
        ruleW1(sequence);
        ruleW2(sequence);
        ruleW3(sequence);
        ruleW4(sequence);
        ruleW5(sequence);
        ruleW6(sequence);
        ruleW7(sequence);
        try ruleN0(arena, sequence);
        ruleN1(sequence);
        ruleN2(sequence);
        ruleI1(sequence);
        ruleI2(sequence);
    }
    return kept;
}

fn resolve(arena: Allocator, input: []const u21, paragraph_level: u8) !Resolved {
    const kept = try embed(arena, input, paragraph_level);
    ruleL1(kept, paragraph_level);

    const levels = try arena.alloc(u8, input.len);
    @memset(levels, 0);
    for (kept) |character| levels[character.index] = character.level;
    return .{
        .paragraph_level = paragraph_level,
        .levels = levels,
        .order = try ruleL2(arena, kept),
    };
}

/// BD3: the direction of an embedding level.
fn bd3(level: u8) Class {
    return if (level % 2 == 0) .L else .R;
}

/// BD8: an isolate initiator is a character of type LRI, RLI, or FSI.
fn bd8(class: Class) bool {
    return class == .LRI or class == .RLI or class == .FSI;
}

/// BD9: the matching PDI for the isolate initiator at `initiator`.
fn bd9(characters: []const Character, initiator: usize) ?usize {
    var counter: usize = 1;
    for (characters[initiator + 1 ..], initiator + 1..) |character, index| {
        if (bd8(character.original)) counter += 1;
        if (character.original == .PDI) counter -= 1;
        if (counter == 0) return index;
    }
    return null;
}

/// P2: the first character of type L, AL, or R, skipping over any characters
/// between an isolate initiator and its matching PDI or, if it has no matching
/// PDI, the end of the paragraph.
fn ruleP2(characters: []const Character) ?Class {
    var index: usize = 0;
    while (index < characters.len) : (index += 1) {
        const class = characters[index].original;
        if (class == .L or class == .AL or class == .R) return class;
        if (bd8(class)) index = bd9(characters, index) orelse return null;
    }
    return null;
}

/// P3: one for AL or R, otherwise zero.
fn ruleP3(found: ?Class) u8 {
    return if (found == .AL or found == .R) 1 else 0;
}

/// The variables of X1-X8.
const Explicit = struct {
    stack: [max_depth + 2]Entry,
    stack_len: usize,
    overflow_isolate_count: usize,
    overflow_embedding_count: usize,
    valid_isolate_count: usize,

    const Entry = struct {
        embedding_level: u8,
        /// L, R, or null for neutral.
        directional_override: ?Class,
        directional_isolate: bool,
    };

    fn last(self: *const Explicit) Entry {
        return self.stack[self.stack_len - 1];
    }

    fn push(self: *Explicit, entry: Entry) void {
        self.stack[self.stack_len] = entry;
        self.stack_len += 1;
    }

    fn pop(self: *Explicit) void {
        self.stack_len -= 1;
    }

    /// The least level of the direction greater than that of the last entry.
    fn leastGreater(self: *const Explicit, direction: Class) u8 {
        const level = self.last().embedding_level + 1;
        return if (bd3(level) == direction) level else level + 1;
    }

    fn isValid(self: *const Explicit, new_level: u8) bool {
        return new_level <= max_depth and
            self.overflow_isolate_count == 0 and
            self.overflow_embedding_count == 0;
    }

    /// The steps X2-X5 have in common.
    fn embed(self: *Explicit, direction: Class, directional_override: ?Class) void {
        const new_level = self.leastGreater(direction);
        if (self.isValid(new_level)) {
            self.push(.{
                .embedding_level = new_level,
                .directional_override = directional_override,
                .directional_isolate = false,
            });
        } else if (self.overflow_isolate_count == 0) {
            self.overflow_embedding_count += 1;
        }
    }

    /// The steps X5a and X5b have in common.
    fn isolate(self: *Explicit, character: *Character, direction: Class) void {
        self.assign(character);
        const new_level = self.leastGreater(direction);
        if (self.isValid(new_level)) {
            self.valid_isolate_count += 1;
            self.push(.{
                .embedding_level = new_level,
                .directional_override = null,
                .directional_isolate = true,
            });
        } else {
            self.overflow_isolate_count += 1;
        }
    }

    /// Give a character the level of the last entry, and its override if that
    /// is not neutral.
    fn assign(self: *const Explicit, character: *Character) void {
        character.embedding_level = self.last().embedding_level;
        if (self.last().directional_override) |class| character.current = class;
    }
};

/// X1: process each character, applying rules X2 through X8.
fn ruleX1(paragraph: []Character, paragraph_level: u8) void {
    var state: Explicit = .{
        .stack = undefined,
        .stack_len = 0,
        .overflow_isolate_count = 0,
        .overflow_embedding_count = 0,
        .valid_isolate_count = 0,
    };
    state.push(.{
        .embedding_level = paragraph_level,
        .directional_override = null,
        .directional_isolate = false,
    });
    for (paragraph, 0..) |*character, index| switch (character.original) {
        .RLE => ruleX2(&state),
        .LRE => ruleX3(&state),
        .RLO => ruleX4(&state),
        .LRO => ruleX5(&state),
        .RLI => ruleX5a(&state, character),
        .LRI => ruleX5b(&state, character),
        .FSI => ruleX5c(&state, paragraph, index),
        .PDI => ruleX6a(&state, character),
        .PDF => ruleX7(&state),
        .B => ruleX8(character, paragraph_level),
        .BN => {},
        else => ruleX6(&state, character),
    };
}

/// X2: with each RLE.
fn ruleX2(state: *Explicit) void {
    state.embed(.R, null);
}

/// X3: with each LRE.
fn ruleX3(state: *Explicit) void {
    state.embed(.L, null);
}

/// X4: with each RLO.
fn ruleX4(state: *Explicit) void {
    state.embed(.R, .R);
}

/// X5: with each LRO.
fn ruleX5(state: *Explicit) void {
    state.embed(.L, .L);
}

/// X5a: with each RLI.
fn ruleX5a(state: *Explicit, character: *Character) void {
    state.isolate(character, .R);
}

/// X5b: with each LRI.
fn ruleX5b(state: *Explicit, character: *Character) void {
    state.isolate(character, .L);
}

/// X5c: with each FSI, apply P2 and P3 to the characters between the FSI and
/// its matching PDI or, if there is none, the end of the paragraph.
fn ruleX5c(state: *Explicit, paragraph: []Character, index: usize) void {
    const end = bd9(paragraph, index) orelse paragraph.len;
    if (ruleP3(ruleP2(paragraph[index + 1 .. end])) == 1) {
        ruleX5a(state, &paragraph[index]);
    } else {
        ruleX5b(state, &paragraph[index]);
    }
}

/// X6: for all types besides B, BN, and the explicit formatting characters.
fn ruleX6(state: *Explicit, character: *Character) void {
    state.assign(character);
}

/// X6a: with each PDI.
fn ruleX6a(state: *Explicit, character: *Character) void {
    if (state.overflow_isolate_count > 0) {
        state.overflow_isolate_count -= 1;
    } else if (state.valid_isolate_count == 0) {
        // This PDI does not match any isolate initiator.
    } else {
        state.overflow_embedding_count = 0;
        while (!state.last().directional_isolate) state.pop();
        state.pop();
        state.valid_isolate_count -= 1;
    }
    state.assign(character);
}

/// X7: with each PDF.
fn ruleX7(state: *Explicit) void {
    if (state.overflow_isolate_count > 0) {
        // This PDF is within the scope of an overflow isolate initiator.
    } else if (state.overflow_embedding_count > 0) {
        state.overflow_embedding_count -= 1;
    } else if (!state.last().directional_isolate and state.stack_len >= 2) {
        state.pop();
    }
}

/// X8: paragraph separators are assigned the paragraph embedding level.
fn ruleX8(character: *Character, paragraph_level: u8) void {
    character.embedding_level = paragraph_level;
}

/// X9: remove all RLE, LRE, RLO, LRO, PDF, and BN characters.
fn ruleX9(arena: Allocator, paragraph: []const Character) ![]Character {
    var kept: std.ArrayList(Character) = .empty;
    for (paragraph) |character| {
        if (!isRemoved(character.original)) try kept.append(arena, character);
    }
    return kept.items;
}

fn isRemoved(class: Class) bool {
    return switch (class) {
        .RLE, .LRE, .RLO, .LRO, .PDF, .BN => true,
        else => false,
    };
}

const Run = struct { start: usize, end: usize };

/// BD7: the maximal substrings of characters that have the same level.
fn bd7(arena: Allocator, kept: []const Character) ![]const Run {
    var runs: std.ArrayList(Run) = .empty;
    var start: usize = 0;
    for (1..kept.len + 1) |end| {
        if (end < kept.len and
            kept[end].embedding_level == kept[start].embedding_level) continue;
        try runs.append(arena, .{ .start = start, .end = end });
        start = end;
    }
    return runs.items;
}

/// X10: compute the isolating run sequences as BD13 does, and the sos and eos
/// of each.
fn ruleX10(arena: Allocator, kept: []Character, paragraph_level: u8) ![]const Sequence {
    if (kept.len == 0) return &.{};

    const matching_pdi = try arena.alloc(?usize, kept.len);
    const is_matched_pdi = try arena.alloc(bool, kept.len);
    @memset(matching_pdi, null);
    @memset(is_matched_pdi, false);
    for (kept, 0..) |character, index| {
        if (!bd8(character.original)) continue;
        matching_pdi[index] = bd9(kept, index);
        if (matching_pdi[index]) |match| is_matched_pdi[match] = true;
    }

    const runs = try bd7(arena, kept);
    var sequences: std.ArrayList(Sequence) = .empty;
    for (runs) |first| {
        if (is_matched_pdi[first.start]) continue;
        var characters: std.ArrayList(*Character) = .empty;
        var run = first;
        while (true) {
            for (kept[run.start..run.end]) |*character| try characters.append(arena, character);
            const match = matching_pdi[run.end - 1] orelse break;
            run = for (runs) |next| {
                if (next.start == match) break next;
            } else unreachable;
        }

        const level = kept[first.start].embedding_level;
        const before = if (first.start == 0)
            paragraph_level
        else
            kept[first.start - 1].embedding_level;
        const after = if (run.end == kept.len or bd8(kept[run.end - 1].original))
            paragraph_level
        else
            kept[run.end].embedding_level;
        try sequences.append(arena, .{
            .characters = characters.items,
            .level = level,
            .sos = bd3(@max(level, before)),
            .eos = bd3(@max(level, after)),
        });
    }
    return sequences.items;
}

/// W1: change each NSM to ON after an isolate initiator or PDI, and to the
/// type of the previous character otherwise.
fn ruleW1(sequence: Sequence) void {
    var previous = sequence.sos;
    for (sequence.characters) |character| {
        if (character.current == .NSM) {
            character.current = if (bd8(previous) or previous == .PDI) .ON else previous;
        }
        previous = character.current;
    }
}

/// W2: search backward from each EN until the first strong type. If an AL is
/// found, change the EN to AN.
fn ruleW2(sequence: Sequence) void {
    for (sequence.characters, 0..) |character, index| {
        if (character.current != .EN) continue;
        if (strongBefore(sequence, index) == .AL) character.current = .AN;
    }
}

/// The first R, L, AL, or sos before a position.
fn strongBefore(sequence: Sequence, position: usize) Class {
    var index = position;
    while (index > 0) {
        index -= 1;
        const class = sequence.characters[index].current;
        if (class == .R or class == .L or class == .AL) return class;
    }
    return sequence.sos;
}

/// W3: change all ALs to R.
fn ruleW3(sequence: Sequence) void {
    for (sequence.characters) |character| {
        if (character.current == .AL) character.current = .R;
    }
}

/// W4: a single ES between two EN changes to EN. A single CS between two
/// numbers of the same type changes to that type.
fn ruleW4(sequence: Sequence) void {
    const characters = sequence.characters;
    for (characters, 0..) |character, index| {
        if (index == 0 or index + 1 == characters.len) continue;
        const before = characters[index - 1].current;
        const after = characters[index + 1].current;
        if (before != after) continue;
        switch (character.current) {
            .ES => if (before == .EN) {
                character.current = .EN;
            },
            .CS => if (before == .EN or before == .AN) {
                character.current = before;
            },
            else => {},
        }
    }
}

/// W5: a sequence of ETs adjacent to an EN changes to all ENs.
fn ruleW5(sequence: Sequence) void {
    const characters = sequence.characters;
    var start: usize = 0;
    while (start < characters.len) : (start += 1) {
        if (characters[start].current != .ET) continue;
        var end = start;
        while (end < characters.len and characters[end].current == .ET) end += 1;
        const is_after_number = start > 0 and characters[start - 1].current == .EN;
        const is_before_number = end < characters.len and characters[end].current == .EN;
        if (is_after_number or is_before_number) {
            for (characters[start..end]) |character| character.current = .EN;
        }
        start = end - 1;
    }
}

/// W6: all remaining separators and terminators change to ON.
fn ruleW6(sequence: Sequence) void {
    for (sequence.characters) |character| switch (character.current) {
        .ES, .ET, .CS => character.current = .ON,
        else => {},
    };
}

/// W7: search backward from each EN until the first strong type. If an L is
/// found, change the EN to L.
fn ruleW7(sequence: Sequence) void {
    for (sequence.characters, 0..) |character, index| {
        if (character.current != .EN) continue;
        if (strongBefore(sequence, index) == .L) character.current = .L;
    }
}

/// Bidi_Paired_Bracket for the brackets this file generates.
const brackets = [_]struct { open: u21, close: u21 }{
    .{ .open = '(', .close = ')' },
    .{ .open = '[', .close = ']' },
    .{ .open = 0x2329, .close = 0x232A },
    .{ .open = 0x3008, .close = 0x3009 },
};

/// BD14: the Bidi_Paired_Bracket of an opening paired bracket, whose current
/// type is ON.
fn bd14(character: *const Character) ?u21 {
    if (character.current != .ON) return null;
    for (brackets) |bracket| {
        if (character.cp == bracket.open) return bracket.close;
    }
    return null;
}

/// BD15: whether this is a closing paired bracket, whose current type is ON.
fn bd15(character: *const Character) bool {
    if (character.current != .ON) return false;
    for (brackets) |bracket| {
        if (character.cp == bracket.close) return true;
    }
    return false;
}

/// U+3009 and U+232A are treated as equivalent.
fn canonical(bracket: u21) u21 {
    return if (bracket == 0x232A) 0x3009 else bracket;
}

const Pair = struct {
    open: usize,
    close: usize,

    fn lessThan(_: void, left: Pair, right: Pair) bool {
        return left.open < right.open;
    }
};

/// BD16: the bracket pairs, in the order of their opening brackets.
fn bd16(arena: Allocator, sequence: Sequence) ![]const Pair {
    var stack: [63]struct { bracket: u21, position: usize } = undefined;
    var stack_len: usize = 0;
    var pairs: std.ArrayList(Pair) = .empty;
    for (sequence.characters, 0..) |character, position| {
        if (bd14(character)) |bracket| {
            if (stack_len == stack.len) return &.{};
            stack[stack_len] = .{ .bracket = bracket, .position = position };
            stack_len += 1;
        } else if (bd15(character)) {
            var element = stack_len;
            while (element > 0) {
                element -= 1;
                if (canonical(stack[element].bracket) != canonical(character.cp)) continue;
                try pairs.append(arena, .{ .open = stack[element].position, .close = position });
                stack_len = element;
                break;
            }
        }
    }
    mem.sort(Pair, pairs.items, {}, Pair.lessThan);
    return pairs.items;
}

/// Within N0 and N1, EN and AN are treated as R. Null for the other types.
fn strong(class: Class) ?Class {
    return switch (class) {
        .L => .L,
        .R, .EN, .AN => .R,
        else => null,
    };
}

/// N0: process bracket pairs in the order of their opening brackets.
fn ruleN0(arena: Allocator, sequence: Sequence) !void {
    const embedding = bd3(sequence.level);
    for (try bd16(arena, sequence)) |pair| {
        var found_embedding = false;
        var found_opposite = false;
        for (sequence.characters[pair.open + 1 .. pair.close]) |character| {
            const class = strong(character.current) orelse continue;
            if (class == embedding) found_embedding = true else found_opposite = true;
        }
        if (found_embedding) {
            setPair(sequence, pair, embedding);
        } else if (found_opposite) {
            // The preceding strong type is either the opposite direction,
            // which establishes the context, or the embedding direction.
            var index = pair.open;
            const context = while (index > 0) {
                index -= 1;
                if (strong(sequence.characters[index].current)) |class| break class;
            } else sequence.sos;
            setPair(sequence, pair, context);
        }
    }
}

/// Set both brackets, and any characters whose original type is NSM that
/// immediately follow one of them.
fn setPair(sequence: Sequence, pair: Pair, class: Class) void {
    for ([_]usize{ pair.open, pair.close }) |position| {
        sequence.characters[position].current = class;
        for (sequence.characters[position + 1 ..]) |character| {
            if (character.original != .NSM) break;
            character.current = class;
        }
    }
}

fn isNeutralOrIsolate(class: Class) bool {
    return switch (class) {
        .B, .S, .WS, .ON, .FSI, .LRI, .RLI, .PDI => true,
        else => false,
    };
}

/// N1: a sequence of NIs takes the direction of the surrounding strong text if
/// the text on both sides has the same direction.
fn ruleN1(sequence: Sequence) void {
    const characters = sequence.characters;
    var start: usize = 0;
    while (start < characters.len) : (start += 1) {
        if (!isNeutralOrIsolate(characters[start].current)) continue;
        var end = start;
        while (end < characters.len and isNeutralOrIsolate(characters[end].current)) end += 1;
        const before = if (start == 0) sequence.sos else strong(characters[start - 1].current).?;
        const after = if (end == characters.len)
            sequence.eos
        else
            strong(characters[end].current).?;
        if (before == after) {
            for (characters[start..end]) |character| character.current = before;
        }
        start = end - 1;
    }
}

/// N2: any remaining NIs take the embedding direction.
fn ruleN2(sequence: Sequence) void {
    for (sequence.characters) |character| {
        if (isNeutralOrIsolate(character.current)) character.current = bd3(sequence.level);
    }
}

/// I1: at an even level, R goes up one level, and AN and EN go up two.
fn ruleI1(sequence: Sequence) void {
    if (sequence.level % 2 != 0) return;
    for (sequence.characters) |character| {
        character.level = character.embedding_level + @as(u8, switch (character.current) {
            .R => 1,
            .AN, .EN => 2,
            else => 0,
        });
    }
}

/// I2: at an odd level, L, EN, and AN go up one level.
fn ruleI2(sequence: Sequence) void {
    if (sequence.level % 2 != 1) return;
    for (sequence.characters) |character| {
        character.level = character.embedding_level + @as(u8, switch (character.current) {
            .L, .EN, .AN => 1,
            else => 0,
        });
    }
}

/// L1: reset separators to the paragraph level, and any sequence of whitespace
/// and isolate formatting characters before a separator or the end of the line.
/// The types here are the original types.
fn ruleL1(line: []Character, paragraph_level: u8) void {
    for (line, 0..) |*character, index| {
        const next = for (line[index..]) |following| {
            const class = following.original;
            if (class != .WS and class != .PDI and !bd8(class)) break class;
        } else null;
        if (next == null or next == .S or next == .B) character.level = paragraph_level;
    }
}

/// L2: from the highest level to the lowest odd level, reverse any contiguous
/// sequence of characters that are at that level or higher.
fn ruleL2(arena: Allocator, line: []const Character) ![]usize {
    const visual = try arena.dupe(Character, line);
    var highest: u8 = 0;
    var lowest_odd: u8 = 255;
    for (line) |character| {
        highest = @max(highest, character.level);
        if (character.level % 2 == 1) lowest_odd = @min(lowest_odd, character.level);
    }
    var level = highest;
    while (level >= lowest_odd) : (level -= 1) {
        var start: usize = 0;
        while (start < visual.len) : (start += 1) {
            var end = start;
            while (end < visual.len and visual[end].level >= level) end += 1;
            if (end == start) continue;
            mem.reverse(Character, visual[start..end]);
            start = end - 1;
        }
    }
    const order = try arena.alloc(usize, visual.len);
    for (order, visual) |*index, character| index.* = character.index;
    return order;
}

// One code point for each class.
const l = 'a';
const r = 0x05D0;
const al = 0x0627;
const en = '0';
const es = '+';
const et = '#';
const an = 0x0660;
const cs = ',';
const nsm = 0x0300;
const bn = 0x00AD;
const b = 0x2029;
const s = 0x0009;
const ws = ' ';
const on = '!';
const lre = 0x202A;
const lro = 0x202D;
const rle = 0x202B;
const rlo = 0x202E;
const pdf = 0x202C;
const lri = 0x2066;
const rli = 0x2067;
const fsi = 0x2068;
const pdi = 0x2069;

/// A check that the package and the reference agree, in all three directions,
/// on the input between `prefix` and `suffix`. A failure prints the input
/// without them.
fn agreeBetween(comptime prefix: []const u21, comptime suffix: []const u21) generate.Check {
    return struct {
        fn check(arena: Allocator, input: []const u21) !bool {
            const paragraph = try mem.concat(arena, u21, &.{ prefix, input, suffix });
            const level = try paragraphLevel(arena, paragraph);
            const expected = [_]Resolved{
                try resolve(arena, paragraph, 0),
                try resolve(arena, paragraph, 1),
            };
            return bidi.paragraphLevel(paragraph) == level and
                isEqual(expected[level], try paragraphs.resolve(arena, paragraph, .auto)) and
                isEqual(expected[0], try paragraphs.resolve(arena, paragraph, .ltr)) and
                isEqual(expected[1], try paragraphs.resolve(arena, paragraph, .rtl));
        }
    }.check;
}

/// The levels of the characters X9 removes are unspecified.
fn isEqual(expected: Resolved, actual: Resolved) bool {
    if (expected.paragraph_level != actual.paragraph_level) return false;
    if (expected.levels.len != actual.levels.len) return false;
    if (!mem.eql(usize, expected.order, actual.order)) return false;
    for (expected.order) |index| {
        if (expected.levels[index] != actual.levels[index]) return false;
    }
    return true;
}

const agree = agreeBetween(&.{}, &.{});

/// A check that each of the two lines around every break has the order that the
/// reference gives it.
fn agreeOnLines(arena: Allocator, input: []const u21) !bool {
    const scratch = try arena.alloc(bidi.Scratch, input.len);
    const levels = try arena.alloc(u8, input.len);
    for ([_]bidi.Direction{ .ltr, .rtl }, 0..) |direction, paragraph_level| {
        const level = bidi.resolve(input, direction, scratch, levels);
        const kept = try embed(arena, input, @intCast(paragraph_level));
        for (0..input.len + 1) |cut| {
            const split = for (kept, 0..) |character, index| {
                if (character.index >= cut) break index;
            } else kept.len;
            const lines = [_]struct { usize, usize, []const Character }{
                .{ 0, cut, kept[0..split] },
                .{ cut, input.len, kept[split..] },
            };
            for (lines) |line| {
                const start, const end, const characters = line;
                const reference = try arena.dupe(Character, characters);
                ruleL1(reference, @intCast(paragraph_level));
                const line_levels = try arena.dupe(u8, levels[start..end]);
                const order =
                    try paragraphs.reorder(arena, input[start..end], level, line_levels);
                const expected = try ruleL2(arena, reference);
                if (order.len != expected.len) return false;
                for (order, expected) |actual, index| {
                    if (start + actual != index) return false;
                }
                for (reference) |character| {
                    if (line_levels[character.index - start] != character.level) return false;
                }
            }
        }
    }
    return true;
}

test "lines of a paragraph" {
    const alphabet = [_]u21{
        l, r, al, en, an, ws, ws, s, on, bn, lri, rli, pdi, rle, pdf, '(', ')',
    };
    try generate.exhaustive(agreeOnLines, &alphabet, 2);
    try generate.random(agreeOnLines, &alphabet, 16, 500);
}

test "a removed character stays in the run around it" {
    // Shaping needs a joiner to have the level of the character before it. Only
    // inside white space that L1 resets, it goes along.
    const zwj = 0x200D;
    const input = [_]u21{ rle, al, ws, zwj, ws, zwj, s, zwj, al, zwj };
    var scratch: [input.len]bidi.Scratch = undefined;
    var levels: [input.len]u8 = undefined;
    var order: [input.len]usize = undefined;
    try testing.expectEqual(0, bidi.resolve(&input, .ltr, &scratch, &levels));
    try testing.expectEqualSlices(u8, &.{ 0, 1, 1, 1, 1, 1, 1, 1, 1, 1 }, &levels);
    bidi.reorder(&input, 0, &levels, &order);
    try testing.expectEqualSlices(u8, &.{ 0, 1, 0, 0, 0, 0, 0, 1, 1, 1 }, &levels);
    try testing.expectEqualSlices(usize, &.{ 0, 1, 2, 3, 4, 5, 6, 9, 8, 7 }, &order);
}

test "X8 ends every embedding, override, and isolate" {
    // B PDI a RLE a PDI b, alone and after formatting that is still open. 130
    // initiators pass the depth limit.
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const tail = [_]u21{ b, pdi, l, rle, l, pdi, l };
    const kept = [_]usize{ 0, 1, 2, 4, 5, 6 };
    const alone = try paragraphs.resolve(arena.allocator(), &tail, .ltr);
    inline for (.{ rle, rlo, rli }) |initiator| inline for (.{ 1, 130 }) |count| {
        const input = comptime repeat(&.{initiator}, count) ++ tail;
        const resolved = try paragraphs.resolve(arena.allocator(), &input, .ltr);
        for (kept, [_]u8{ 0, 0, 0, 2, 2, 2 }) |index, level| {
            try testing.expectEqual(level, alone.levels[index]);
            try testing.expectEqual(level, resolved.levels[count + index]);
        }
    };

    // The PDI does not close the isolate before the separator, which would put
    // the initiator between two R.
    const open = [_]u21{ r, rli, l, b, pdi, r };
    const resolved = try paragraphs.resolve(arena.allocator(), &open, .ltr);
    try testing.expectEqualSlices(u8, &.{ 1, 0, 2, 0, 1, 1 }, resolved.levels);
}

test "every short sequence of classes and brackets" {
    const alphabet = [_]u21{
        l,   r,   al,  en,  es,  et,  an,  cs,  nsm, bn,  s,   ws, on,
        lre, lro, rle, rlo, pdf, lri, rli, fsi, pdi, '(', ')',
    };
    try generate.exhaustive(agree, &alphabet, 3);
}

test "every short sequence before a separator" {
    const alphabet = [_]u21{ l, r, en, on, ws, lre, lro, rle, rlo, rli };
    try generate.exhaustive(agreeBetween(&.{}, &.{b}), &alphabet, 3);
}

test "explicit formatting" {
    const alphabet = [_]u21{
        lre, lro, rle, rlo, pdf, pdf, lri, rli, fsi, pdi, pdi,
        l,   r,   al,  en,  an,  nsm, nsm, ws,  on,  s,   bn,
        '(', ')',
    };
    try generate.random(agree, &alphabet, 40, 400);
    try generate.random(agreeBetween(&.{}, &.{b}), &alphabet, 40, 100);
}

test "numbers and marks" {
    const short = [_]u21{ r, al, en, cs, et };
    try generate.exhaustive(agree, &short, 4);
    const alphabet = [_]u21{
        l,  r,   al,  en,  en,  en,  an,  an, es, cs, cs, et, et,
        ws, nsm, nsm, rle, pdf, rli, pdi, bn,
    };
    try generate.random(agree, &alphabet, 12, 2000);
}

test "brackets" {
    const alphabet = [_]u21{
        '(', ')', '[', ']', 0x2329, 0x232A, 0x3008, 0x3009, l,   r,   en,
        an,  nsm, nsm, ws,  bn,     lri,    rli,    pdi,    rlo, lro, pdf,
    };
    try generate.random(agree, &alphabet, 24, 500);

    // Between opposite directions, a bracket that pairs differs from one that
    // is an ordinary neutral.
    const angles = [_]u21{ 0x2329, 0x232A, 0x3008, 0x3009, r };
    try generate.exhaustive(agreeBetween(&.{r}, &.{l}), &angles, 3);
    const crossed = [_]u21{ '(', ')', '[', ']', r };
    try generate.exhaustive(agreeBetween(&.{ r, '(' }, &.{l}), &crossed, 4);
    const short = [_]u21{ '(', ')', '[', ']', l, r, en, an, nsm };
    try generate.random(agreeBetween(&.{r}, &.{l}), &short, 8, 1500);
    // N0 makes the first pair L, so a number after it is the context of the
    // second pair.
    const number = agreeBetween(&.{ r, '(', l, r, ')' }, &.{ r, ')', l });
    try generate.exhaustive(number, &.{ en, an, '(' }, 3);
}

/// The same check for `first` and then the input, with a PDF before every
/// embedding initiator of the input so that they all open the same level. One
/// level then holds characters with and without an override.
fn agreeOnOneLevel(comptime first: []const u21) generate.Check {
    return struct {
        fn check(arena: Allocator, input: []const u21) !bool {
            var paragraph: std.ArrayList(u21) = .empty;
            try paragraph.appendSlice(arena, first);
            for (input) |cp| switch (cp) {
                lre, lro, rle, rlo => try paragraph.appendSlice(arena, &.{ pdf, cp }),
                else => try paragraph.append(arena, cp),
            };
            return agree(arena, paragraph.items);
        }
    }.check;
}

test "overrides within a level" {
    const marks = [_]u21{ rlo, l, '(', ')', nsm };
    try generate.exhaustive(agreeOnOneLevel(&.{ rle, l }), &marks, 5);
    const isolates = [_]u21{ rle, rlo, l, rli, pdi };
    try generate.exhaustive(agreeOnOneLevel(&.{ rle, l }), &isolates, 4);
    const all = [_]u21{ lre, lro, l, r, en, '(', ')', nsm };
    try generate.random(agreeOnOneLevel(&.{ lre, r }), &all, 12, 2000);
}

fn repeat(comptime unit: []const u21, comptime count: usize) [unit.len * count]u21 {
    var out: [unit.len * count]u21 = undefined;
    for (&out, 0..) |*cp, index| cp.* = unit[index % unit.len];
    return out;
}

test "nesting around max_depth" {
    const embeddings = comptime repeat(&.{ rle, lre }, 62);
    const isolates = comptime repeat(&.{ rli, lri }, 62);
    const suffix = [_]u21{ on, pdf, l, pdi, rle, r, pdf, pdf, on };

    const short = [_]u21{ lre, rle, rli, pdf, pdi };
    try generate.exhaustive(agreeBetween(&embeddings, &suffix), &short, 3);
    const alphabet = [_]u21{ lre, rle, rlo, lri, rli, fsi, pdf, pdi, l, r };
    try generate.random(agreeBetween(&isolates, &suffix), &alphabet, 8, 80);
}

test "nesting past max_depth" {
    const alphabet = [_]u21{
        lre, lre, lro, rle, rle, rlo, lri, lri, rli, rli, fsi, pdf, pdi, l, r, en,
    };
    try generate.random(agree, &alphabet, 300, 20);
}

test "63 open brackets" {
    // The first pair resolves to R, but only while BD16 finds any pairs.
    const prefix = [_]u21{ r, '(', r, ')', l } ++ comptime repeat(&.{'('}, 62);
    try generate.exhaustive(agreeBetween(&prefix, &.{ l, ')', ')' }), &.{ '(', ')', l, r }, 3);
}
