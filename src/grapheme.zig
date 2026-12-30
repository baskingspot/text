//! Extended grapheme clusters from UAX #29, over valid UTF-8.
//!
//! The rules depend on the text before a position only through a `State`, and
//! on a code point only through its `Symbol`. So a table holds the next state
//! and the answer for every pair, computed at compile time from `advance` and
//! `separates`, which state the rules.

const std = @import("std");
const unicode = std.unicode;

const tables = @import("tables.zig");
/// The combinations of properties that code points have, one symbol for each.
/// Plain `extend` is ZWNJ, which continues GB11 but interrupts GB9c.
const Symbol = tables.Grapheme;

/// The Grapheme_Cluster_Break property.
pub const GraphemeBreak = tables.GraphemeBreak;
/// The Indic_Conjunct_Break property.
pub const InCb = tables.InCb;

/// The Grapheme_Cluster_Break property of `cp`.
pub fn graphemeBreak(cp: u21) GraphemeBreak {
    return switch (symbol(cp)) {
        .other, .pictograph, .emoji, .consonant, .linker => .Other,
        .cr => .CR,
        .lf => .LF,
        .control => .Control,
        .ri => .Regional_Indicator,
        .prepend => .Prepend,
        .spacing => .SpacingMark,
        .l => .L,
        .v => .V,
        .t => .T,
        .lv => .LV,
        .lvt => .LVT,
        .extend, .extend_linker, .extend_indic => .Extend,
        .zwj => .ZWJ,
    };
}

/// The Indic_Conjunct_Break property of `cp`.
pub fn indicConjunctBreak(cp: u21) InCb {
    return switch (symbol(cp)) {
        .consonant => .Consonant,
        .linker, .extend_linker => .Linker,
        .extend_indic, .zwj => .Extend,
        else => .None,
    };
}

/// True when `cp` has the Extended_Pictographic property.
pub fn isExtendedPictographic(cp: u21) bool {
    return isPictograph(symbol(cp));
}

fn symbol(cp: u21) Symbol {
    return @fromBackingInt(@intCast(tables.grapheme.get(cp)));
}

fn isPictograph(s: Symbol) bool {
    return s == .pictograph or s == .emoji;
}

fn extendsPictograph(s: Symbol) bool {
    return s == .extend or s == .extend_indic or s == .extend_linker;
}

fn extendsLinker(s: Symbol) bool {
    return s == .extend_indic or s == .zwj;
}

const State = enum(u7) {
    start,
    other,
    cr,
    control,
    l,
    v,
    t,
    prepend,
    linker,
    pictograph,
    joined,
    odd_ri,
    pictograph_linker,
    joined_linker,

    fn hasLinker(a: State) bool {
        return a == .linker or a == .pictograph_linker or a == .joined_linker;
    }
};
const Step = packed struct(u8) { state: State, boundary: bool };

fn advance(a: State, b: Symbol) State {
    // A virama can start GB9c while continuing GB11. ZWJ preserves both,
    // but a further Indic extender after ZWJ preserves only GB9c.
    const linked = b == .linker or b == .extend_linker or (a.hasLinker() and extendsLinker(b));
    if (a == .pictograph or a == .pictograph_linker) {
        if (extendsPictograph(b)) return if (linked) .pictograph_linker else .pictograph;
        if (b == .zwj) return if (linked) .joined_linker else .joined;
    }
    if (linked) return .linker;
    return switch (b) {
        .cr => .cr,
        .control, .lf => .control,
        .l => .l,
        .v, .lv => .v,
        .t, .lvt => .t,
        .prepend => .prepend,
        .pictograph, .emoji => .pictograph,
        .ri => if (a == .odd_ri) .other else .odd_ri,
        else => .other,
    };
}

fn separates(a: State, b: Symbol) bool {
    // The iterator reports cluster ends, so omit the initial zero (GB1).
    if (a == .start) return false;
    if (a == .cr and b == .lf) return false; // GB3
    if (a == .cr or a == .control) return true; // GB4
    if (b == .cr or b == .control or b == .lf) return true; // GB5
    if (a == .l and (b == .l or b == .v or b == .lv or b == .lvt)) return false; // GB6
    if (a == .v and (b == .v or b == .t)) return false; // GB7
    if (a == .t and b == .t) return false; // GB8
    if (extendsPictograph(b) or b == .zwj or b == .spacing) return false; // GB9, GB9a
    if (a == .prepend) return false; // GB9b
    if (a.hasLinker() and b == .consonant) return false; // GB9c
    if ((a == .joined or a == .joined_linker) and isPictograph(b)) return false; // GB11
    if (a == .odd_ri and b == .ri) return false; // GB12–13
    return true; // GB999
}

const transitions = blk: {
    @setEvalBranchQuota(5000);
    const states = std.enums.values(State);
    const symbols = std.enums.values(Symbol);
    var rows: [states.len][symbols.len]Step = undefined;
    for (states, &rows) |a, *row| {
        for (symbols, row) |b, *cell| {
            cell.* = .{ .state = advance(a, b), .boundary = separates(a, b) };
        }
    }
    break :blk rows;
};

fn step(state: State, s: Symbol) Step {
    return transitions[@backingInt(state)][@backingInt(s)];
}

/// Iterates grapheme clusters.
pub const Graphemes = struct {
    input: []const u8,
    /// Where the next cluster starts.
    start: usize,
    /// Everything before this byte went into `state`.
    index: usize,
    state: State,

    /// `input` must be valid UTF-8.
    pub fn init(input: []const u8) Graphemes {
        return .{ .input = input, .start = 0, .index = 0, .state = .start };
    }

    pub inline fn next(self: *Graphemes) ?[]const u8 {
        const start = self.start;
        while (self.index < self.input.len) {
            const index = self.index;
            // A printable ASCII character starts a cluster after most others,
            // and leaves the state as it is.
            if (self.state == .other and std.ascii.isPrint(self.input[index])) {
                self.index += 1;
                self.start = index;
                return self.input[start..index];
            }
            const result = step(self.state, read(self.input, &self.index));
            self.state = result.state;
            if (result.boundary) {
                self.start = index;
                return self.input[start..index];
            }
        }
        if (start == self.input.len) return null;
        self.start = self.input.len;
        return self.input[start..]; // GB2
    }
};

/// Iterate the grapheme clusters of valid UTF-8.
pub fn graphemes(input: []const u8) Graphemes {
    return .init(input);
}

// Dispatches once on the leading byte, for both the code point and its width.
inline fn read(bytes: []const u8, i: *usize) Symbol {
    const s = bytes[i.*..];
    switch (s[0]) {
        0...0x7f => {
            i.* += 1;
            return symbol(s[0]);
        },
        0xc2...0xdf => {
            i.* += 2;
            return symbol(unicode.utf8Decode2(s[0..2].*) catch unreachable);
        },
        0xe0...0xef => {
            i.* += 3;
            return symbol(unicode.utf8Decode3(s[0..3].*) catch unreachable);
        },
        0xf0...0xf4 => {
            i.* += 4;
            return symbol(unicode.utf8Decode4(s[0..4].*) catch unreachable);
        },
        else => unreachable,
    }
}

fn at(bytes: []const u8, i: usize) Symbol {
    var offset = i;
    return read(bytes, &offset);
}

fn back(bytes: []const u8, end: usize) usize {
    var i = end - 1;
    while (bytes[i] & 0xc0 == 0x80) i -= 1;
    return i;
}

// Recover only the history that can change the break before b. In particular
// an offset inside a run of marks does not require replaying the run.
fn leftState(bytes: []const u8, offset: usize, b: Symbol) State {
    var i = back(bytes, offset);
    const a = at(bytes, i);
    if (b == .consonant and extendsLinker(a)) {
        while (i > 0) {
            i = back(bytes, i);
            const s = at(bytes, i);
            if (s == .linker or s == .extend_linker) return .linker;
            if (!extendsLinker(s)) break;
        }
        return .other;
    }
    if (isPictograph(b) and a == .zwj) {
        while (i > 0) {
            i = back(bytes, i);
            const s = at(bytes, i);
            if (isPictograph(s)) return .joined;
            if (!extendsPictograph(s)) break;
        }
        return .other;
    }
    if (b == .ri and a == .ri) {
        var state: State = .odd_ri;
        while (i > 0) {
            i = back(bytes, i);
            if (at(bytes, i) != .ri) break;
            state = step(state, .ri).state;
        }
        return state;
    }
    return step(.start, a).state;
}

/// True when there is a grapheme cluster boundary before the byte at `index` of
/// valid UTF-8. The start and the end of the text are boundaries, unless it is
/// empty. A place inside a code point or past the end is not.
pub fn isGraphemeBoundary(input: []const u8, index: usize) bool {
    if (index > input.len) return false;
    if (index == 0 or index == input.len) return input.len > 0;
    if (input[index - 1] | input[index] < 0x80) {
        return input[index - 1] != '\r' or input[index] != '\n';
    }
    if (input[index] & 0xc0 == 0x80) return false;
    const next = at(input, index);
    return step(leftState(input, index, next), next).boundary;
}

/// The first boundary after `index`, which is the start of any code point of
/// valid UTF-8, or the end of the text if there is none.
pub fn nextGraphemeBoundary(input: []const u8, index: usize) usize {
    var i = index;
    while (i < input.len) {
        i += unicode.utf8ByteSequenceLength(input[i]) catch unreachable;
        if (isGraphemeBoundary(input, i)) break;
    }
    return i;
}

/// The last boundary before `index`, which is the start of any code point of
/// valid UTF-8 or the end of the text. The start of the text if there is none.
pub fn previousGraphemeBoundary(input: []const u8, index: usize) usize {
    var i = index;
    while (i > 0) {
        i = back(input, i);
        if (isGraphemeBoundary(input, i)) break;
    }
    return i;
}

/// The end of the cluster that starts at `start`. Faster than
/// `nextGraphemeBoundary`, but `start` must be a boundary.
pub fn graphemeEnd(input: []const u8, start: usize) usize {
    if (start + 1 < input.len and input[start] | input[start + 1] < 0x80) {
        const crlf = input[start] == '\r' and input[start + 1] == '\n';
        return if (crlf) start + 2 else start + 1;
    }
    var iterator: Graphemes = .init(input[start..]);
    return if (iterator.next()) |cluster| start + cluster.len else start;
}

/// The start of the cluster that ends at `end`. `end` must be a boundary, so
/// this does not have to look back over a row of flags as
/// `previousGraphemeBoundary` does.
pub fn graphemeStart(input: []const u8, end: usize) usize {
    // A boundary between regional indicators proves that the pair on its left
    // is complete. Only Prepend joins that pair from the left (GB9b).
    if (end >= 8 and end < input.len and input[end] == 0xf0 and
        at(input, end) == .ri and at(input, back(input, end)) == .ri)
    {
        var start = end - 8;
        while (start > 0) {
            const before = back(input, start);
            if (at(input, before) != .prepend) break;
            start = before;
        }
        return start;
    }
    return previousGraphemeBoundary(input, end);
}

/// How much of `right` belongs to the last cluster of `left` when `right`
/// follows it. After an edit, segment again from there until a boundary is one
/// that `right` had on its own. The clusters after it did not change. In a row
/// of flags, that can be the end of the row. Each side must be valid UTF-8.
pub fn repairGraphemes(left: []const u8, right: []const u8) usize {
    if (left.len == 0 or right.len == 0) return 0;
    const first = at(right, 0);
    if (step(leftState(left, left.len, first), first).boundary) return 0;
    // leftState recovers only enough for the first break. Replay the last
    // cluster to keep, for example, a pictograph through marks and a ZWJ.
    var i = previousGraphemeBoundary(left, left.len);
    var iterator: Graphemes = .init(right);
    while (i < left.len) iterator.state = step(iterator.state, read(left, &i)).state;
    return iterator.next().?.len;
}

/// Whether to show one cluster of valid UTF-8 as an emoji, by UTS #51: with its
/// variation selector if it has one, otherwise as the first character asks.
/// An emoji sequence can only be an emoji.
pub fn isEmoji(cluster: []const u8) bool {
    if (cluster.len < 3 or (cluster[0] < 0x80 and cluster.len < 4)) return false;
    var it = unicode.Utf8View.initUnchecked(cluster).iterator();
    const first = it.nextCodepoint().?;
    const base = symbol(first);
    const keycap = switch (first) {
        '0'...'9', '#', '*' => true,
        // Alone, a skin tone is a swatch.
        0x1f3fb...0x1f3ff => return true,
        else => false,
    };
    if (base == .ri) return true;
    if (!isPictograph(base) and !keycap) return false;
    while (it.nextCodepoint()) |scalar| switch (scalar) {
        0xfe0e => return false,
        0xfe0f, 0x1f3fb...0x1f3ff, 0xe0020...0xe007f => return true,
        // Joined to another pictograph.
        else => if (!keycap and isPictograph(symbol(scalar))) return true,
    };
    return base == .emoji;
}
