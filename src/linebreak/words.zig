//! Finds words in Thai, Lao, Khmer and Burmese, which put no spaces between
//! them. A linear model adds up integer weights for the letters around a place.
//! It sees only those, so it needs no state and an edit changes little.
//!
//! `tools/words.py` and `tools/train.zig` make the weights in `words.bin`.

const std = @import("std");
const assert = std.debug.assert;

pub const Language = enum {
    thai,
    lao,
    khmer,
    burmese,

    const first: std.EnumArray(Language, u21) = .init(.{
        .thai = 0xe00,
        .lao = 0xe80,
        .khmer = 0x1780,
        .burmese = 0x1000,
    });
};

/// A letter or mark of one of the languages.
pub const Letter = struct {
    language: Language,
    offset: u7,

    // No digits or punctuation, and in the Burmese block no letters that only
    // other languages use.
    pub fn of(scalar: u21) ?Letter {
        const language: Language = switch (scalar) {
            0xe01...0xe3a, 0xe40...0xe4e => .thai,
            0xe81...0xebd, 0xec0...0xece, 0xedc...0xedf => .lao,
            0x1780...0x17d3, 0x17d7, 0x17dc, 0x17dd => .khmer,
            0x1000...0x103f => .burmese,
            else => return null,
        };
        return .{ .language = language, .offset = @intCast(scalar - Language.first.get(language)) };
    }

    // Generated properties decide where a mark attaches. This only has to find
    // the letter that a mark belongs to.
    pub fn mark(self: Letter) bool {
        return switch (self.language) {
            .thai => switch (self.offset) {
                0x31, 0x34...0x3a, 0x47...0x4e => true,
                else => false,
            },
            .lao => switch (self.offset) {
                0x31, 0x34...0x3c, 0x48...0x4e => true,
                else => false,
            },
            .khmer => switch (self.offset) {
                0x34...0x53, 0x5d => true,
                else => false,
            },
            .burmese => self.offset >= 0x2b and self.offset != 0x3f,
        };
    }

    // The next letter goes below this one.
    fn stacks(self: Letter) bool {
        return switch (self.language) {
            .khmer => self.offset == 0x52,
            .burmese => self.offset == 0x39,
            .thai, .lao => false,
        };
    }

    // Vowels that stand and are written on the left of their letter.
    fn leads(self: Letter) bool {
        return switch (self.language) {
            .thai, .lao => self.offset >= 0x40 and self.offset <= 0x44,
            .khmer, .burmese => false,
        };
    }

    // Vowels and repetition signs that follow their letter, but are no marks.
    fn follows(self: Letter) bool {
        return switch (self.language) {
            .thai, .lao => switch (self.offset) {
                0x2f, 0x30, 0x32, 0x33, 0x46 => true,
                0x45 => self.language == .thai,
                0x3d => self.language == .lao,
                else => false,
            },
            .khmer => self.offset == 0x57,
            .burmese => false,
        };
    }
};

pub const before = 3;
pub const after = 4;

/// The letters around a place, from one. Zero is anything else, and what lies
/// behind it.
pub const Window = [before + after]u8;

/// Groups of up to four letters next to each other. Longer than one letter,
/// they touch the place.
const group_max = 4;
pub const group_count = blk: {
    var count = 0;
    for (0..before + after) |start| {
        for (1..group_max + 1) |len| count += @intFromBool(counts(start, len));
    }
    break :blk count;
};

fn counts(start: usize, len: usize) bool {
    if (start + len > before + after) return false;
    return len == 1 or (start <= before and start + len >= before);
}

/// Where the weights of the groups around a place are in a table of a power of
/// two weights. Groups share weights by chance, so no keys need storage.
pub fn indices(window: Window, bits: u5) [group_count]u32 {
    var result: [group_count]u32 = undefined;
    var count: usize = 0;
    inline for (0..before + after) |start| {
        var hash: u32 = start;
        inline for (1..group_max + 1) |len| {
            if (start + len > window.len or (len > 1 and start > before)) break;
            hash = (hash +% window[start + len - 1] +% 1) *% 0x9e3779b1;
            hash ^= hash >> 15;
            if (!comptime counts(start, len)) continue;
            result[count] = (hash *% 0x9e3779b1) >> @intCast(32 - @as(u6, bits));
            count += 1;
        }
    }
    return result;
}

/// Weights of four bits, a table per language. Its size follows from the file.
const tables = @embedFile("words.bin");
const table_len = @divExact(tables.len, std.enums.values(Language).len);
const table_bits = std.math.log2_int(usize, table_len * 2);

/// The place before the letter at index, if the letters allow a break there.
/// Null at the first letter of a run, even though a word does start there.
pub const Place = struct {
    language: Language,
    window: Window,
    /// The answer doesn't depend on this byte or any after it.
    reach: usize,

    pub fn at(text: []const u8, index: usize) ?Place {
        const right = letterAt(text, index) orelse return null;
        const left = letterBefore(text, index) orelse return null;
        if (left.language != right.language) return null;
        if (left.leads() or right.follows() or right.mark()) return null;
        // Only the marks of one letter lie between, so a walk stays linear.
        var i = index;
        while (letterBefore(text, i)) |letter| : (i -= 3) {
            if (letter.stacks()) return null;
            if (!letter.mark()) break;
        } else return null;

        var self: Place = .{ .language = right.language, .window = @splat(0), .reach = undefined };
        i = index;
        for (0..before) |distance| {
            const letter = letterBefore(text, i) orelse break;
            if (letter.language != self.language) break;
            self.window[before - 1 - distance] = @as(u8, letter.offset) + 1;
            i -= 3;
        }
        i = index;
        for (self.window[before..]) |*value| {
            self.reach = i + 3;
            const letter = letterAt(text, i) orelse break;
            if (letter.language != self.language) break;
            value.* = @as(u8, letter.offset) + 1;
            i += 3;
        }
        return self;
    }

    pub fn startsWord(self: *const Place) bool {
        // Here, not at the top of the file: only a program that calls this may
        // contain the weights.
        comptime assert(table_len * 2 == 1 << table_bits);
        const table = tables[@backingInt(self.language) * table_len ..][0..table_len];
        var sum: i32 = 0;
        for (indices(self.window, table_bits)) |i| {
            const pair: packed struct(u8) { even: i4, odd: i4 } = @bitCast(table[i / 2]);
            sum += if (i % 2 == 0) pair.even else pair.odd;
        }
        return sum > 0;
    }
};

// All letters of these languages take three bytes, and no other character ends
// in the same three.
fn letterAt(text: []const u8, index: usize) ?Letter {
    if (text.len - index < 3) return null;
    const bytes = text[index..][0..3];
    if (bytes[0] != 0xe0 and bytes[0] != 0xe1) return null;
    return .of(@as(u21, bytes[0] & 0xf) << 12 | @as(u21, bytes[1] & 0x3f) << 6 | (bytes[2] & 0x3f));
}

fn letterBefore(text: []const u8, index: usize) ?Letter {
    return if (index < 3) null else letterAt(text, index - 3);
}
