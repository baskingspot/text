//! Where a line of text may wrap, from UAX #14.
//!
//! `Iterator` takes valid UTF-8 of any length, reads it once, and allocates
//! nothing. Each end it returns is a place where a new line may start.
//!
//! One choice goes beyond the default rules. LB25 keeps "1/2" together, but in a
//! URL a break may also follow a slash before a digit. A URL starts at "://" and
//! ends at white space or a zero width space.
//!
//! UAX #14 leaves the words of Thai, Lao, Khmer, and Burmese, which have no
//! spaces between them, to other means. `words` finds them with a table of
//! weights. Only a program that asks for them, or uses `words`, contains it.
//!
//! An end can fall inside a grapheme cluster, for example between a space and a
//! combining mark. Combine the ends with grapheme boundaries before showing
//! them.

const std = @import("std");
const testing = std.testing;

const tables = @import("tables.zig");

pub const words = @import("linebreak/words.zig");
/// The Line_Break property after rule LB1, except that SA stays for the
/// letters `words` knows, and with QU and AL split where a rule does.
pub const Class = tables.LineBreak;

/// The class of `cp`. Never `edge`, which is the start or end of a text.
pub fn class(cp: u21) Class {
    return Item.of(cp).class;
}

pub const Options = struct {
    /// Break between the words of Thai, Lao, Khmer, and Burmese. This adds the
    /// 64 KiB of weights in `words`. Without it, text in these languages breaks
    /// only at spaces, punctuation, and zero width spaces.
    words: bool,
};

const Item = packed struct(u8) {
    class: Class,
    /// East_Asian_Width F, W, or H.
    wide: bool = false,
    /// Reserved for a future emoji.
    pictograph: bool = false,

    const edge: Item = .{ .class = .edge };

    fn of(cp: u21) Item {
        return @bitCast(tables.line_break.get(cp));
    }

    // LB10: a mark without a base acts like a letter.
    fn resolve(item: Item) Item {
        return if (isMark(item.class)) .{ .class = .AL } else item;
    }
};

/// Walks valid UTF-8 once, linear in its length. Copy it to resume from the same place later.
pub fn Iterator(comptime options: Options) type {
    return struct {
        text: []const u8,
        index: usize,
        /// Where the current piece starts.
        piece: usize,
        /// The last character and the one before it. Marks count as their base.
        last: Item,
        before: Item,
        /// The last character that is not a space.
        solid: Class,
        /// LB15a: solid is an initial quote that nothing can close yet.
        opened: bool,
        joiner: bool,
        /// LB25: the text ends in a number, or in the bracket after one.
        number: enum { none, open, closed },
        /// LB30a: an odd count of regional indicators ends here.
        odd_indicators: bool,
        /// In a URL: after "://", up to white space or a zero width space.
        url: bool,
        /// No end so far depends on this byte or any after it, except the end of
        /// the text. Past the end of the text if its length mattered to another
        /// end.
        reach: usize,

        const Self = @This();

        pub fn init(text: []const u8) Self {
            return .{
                .text = text,
                .index = 0,
                .piece = 0,
                .last = .edge,
                .before = .edge,
                .solid = .edge,
                .opened = false,
                .joiner = false,
                .number = .none,
                .odd_indicators = false,
                .url = false,
                .reach = 0,
            };
        }

        /// The end of the next piece that has to stay on one line. The last piece
        /// ends the text. A hard line break ends its piece like any other.
        pub fn next(self: *Self) ?usize {
            return self.nextBefore(self.text.len);
        }

        /// Only decide about the ends before limit and the end of the text. Null
        /// once they are all found, and a call with a higher limit goes on from there.
        /// A limit past the end of the text means the end.
        pub fn nextBefore(self: *Self, limit: usize) ?usize {
            const stop = @min(limit, self.text.len);
            while (self.index < stop) {
                const item, const end = self.read(self.index);
                if (self.index != self.piece and !self.joined(item, end)) {
                    self.piece = self.index;
                    return self.index;
                }
                self.take(item, end);
                if (end == self.text.len) return end;
            }
            return null;
        }

        fn read(self: *Self, index: usize) struct { Item, usize } {
            var it: std.unicode.Utf8Iterator = .{ .bytes = self.text, .i = index + 1 };
            var scalar: u21 = self.text[index];
            if (scalar >= 0x80) {
                it.i = index;
                scalar = it.nextCodepoint().?;
            }
            self.reach = @max(self.reach, it.i);
            return .{ .of(scalar), it.i };
        }

        /// The character after the marks at index. Each mark is only skipped by
        /// the few characters that need to look ahead, so a walk stays linear.
        fn peek(self: *Self, index: usize) struct { Item, usize } {
            var i = index;
            while (i < self.text.len) {
                const item, const end = self.read(i);
                if (!isMark(item.class)) return .{ item, end };
                i = end;
            }
            // More text after the end would be read as well.
            self.reach = i + 1;
            return .{ .edge, i };
        }

        // LB9: a mark belongs to the character before it.
        fn attaches(self: *const Self, item: Item) bool {
            if (!isMark(item.class)) return false;
            return switch (self.last.class) {
                .edge, .BK, .CR, .LF, .NL, .SP, .ZW => false,
                else => true,
            };
        }

        fn take(self: *Self, raw: Item, end: usize) void {
            const start = self.index;
            self.index = end;
            self.joiner = raw.class == .ZWJ;
            if (self.attaches(raw)) return;
            const item = raw.resolve();
            const kind = item.class;
            switch (kind) {
                .SP, .BK, .CR, .LF, .NL, .ZW => self.url = false,
                // Tabs and the wide spaces are BA, and the no-break spaces are GL.
                .BA, .GL => if (self.url) {
                    var it: std.unicode.Utf8Iterator = .{ .bytes = self.text, .i = start };
                    if (tables.white_space.contains(it.nextCodepoint().?)) self.url = false;
                },
                .SY => if (std.mem.endsWith(u8, self.text[0..start], ":/")) {
                    self.url = true;
                },
                else => {},
            }
            self.odd_indicators = kind == .RI and !self.odd_indicators;
            self.number = switch (kind) {
                .NU => .open,
                .SY, .IS => if (self.number == .open) .open else .none,
                .CL, .CP => if (self.number == .open) .closed else .none,
                else => .none,
            };
            if (kind != .SP) {
                self.solid = kind;
                self.opened = kind == .initial_quote and switch (self.last.class) {
                    .edge, .BK, .CR, .LF, .NL, .OP, .GL, .SP, .ZW => true,
                    else => isQuote(self.last.class),
                };
            }
            self.before = self.last;
            self.last = item;
        }

        /// Whether the character that ends at end stays with the text before it.
        fn joined(self: *Self, raw: Item, end: usize) bool {
            if (self.attaches(raw)) return true;
            const item = raw.resolve();
            const a = self.last.class;
            const b = item.class;
            switch (a) { // LB4, LB5
                .BK, .LF, .NL => return false,
                .CR => return b == .LF,
                else => {},
            }
            switch (b) { // LB6, LB7
                .BK, .CR, .LF, .NL, .SP, .ZW => return true,
                else => {},
            }
            if (self.solid == .ZW) return false; // LB8
            if (self.joiner) return true; // LB8a
            if (a == .WJ or b == .WJ or a == .GL) return true; // LB11, LB12
            if (b == .GL and a != .SP and !isHyphen(a)) return true; // LB12a
            if (self.joinedPunctuation(item, end)) |result| return result;
            if (a == .CB or b == .CB) return false; // LB20
            if (self.joinedWord(item)) {
                // LB28 holds letters together, but LB1 leaves it to us where these
                // languages may break.
                if (options.words and a == .SA and b == .SA) return !self.startsWord();
                return true;
            }
            return self.joinedNumber(item, end) or self.joinedSyllable(item, end);
        }

        fn startsWord(self: *Self) bool {
            const place = words.Place.at(self.text, self.index) orelse return false;
            self.reach = @max(self.reach, place.reach);
            return place.startsWord();
        }

        // LB13 to LB19a, which can look past spaces.
        fn joinedPunctuation(self: *Self, item: Item, end: usize) ?bool {
            const a = self.last;
            const b = item.class;
            switch (b) {
                .CL, .CP, .EX, .SY => return true, // LB13
                else => {},
            }
            if (self.solid == .OP or self.opened) return true; // LB14, LB15a
            if (b == .final_quote) switch (self.peek(end)[0].class) { // LB15b
                .SP, .GL, .WJ, .CL, .CP, .EX, .IS, .SY => return true,
                .BK, .CR, .LF, .NL, .ZW, .edge => return true,
                else => |after| if (isQuote(after)) return true,
            };
            // LB15c, LB15d
            if (b == .IS) return a.class != .SP or self.peek(end)[0].class != .NU;
            if ((self.solid == .CL or self.solid == .CP) and b == .NS) return true; // LB16
            if (self.solid == .B2 and b == .B2) return true; // LB17
            if (a.class == .SP) return false; // LB18
            // LB19, LB19a. Between East Asian characters, quotes that face the
            // right way show where the quotation starts and ends.
            if (isQuote(b)) {
                if (b != .initial_quote or !a.wide or !self.peek(end)[0].wide) return true;
            }
            if (isQuote(a.class)) {
                if (a.class != .final_quote or !item.wide or !self.before.wide) return true;
            }
            return null;
        }

        // LB20a to LB24, LB28, LB29 and LB30.
        fn joinedWord(self: *const Self, item: Item) bool {
            const a = self.last.class;
            const b = item.class;
            if (isHyphen(a)) {
                if (isAlphabetic(b)) switch (self.before.class) {
                    .edge, .BK, .CR, .LF, .NL, .SP, .ZW, .CB, .GL => return true, // LB20a
                    else => {},
                };
                if (self.before.class == .HL and b != .HL) return true; // LB21a
            }
            switch (b) {
                .BA, .HH, .HY, .NS, .IN => return true, // LB21, LB22
                .HL => if (a == .SY) return true, // LB21b
                else => {},
            }
            if (a == .BB) return true; // LB21
            if (isAlphabetic(a)) {
                if (isAlphabetic(b) or b == .NU or isAffix(b)) return true;
            }
            if (isAlphabetic(b)) {
                if (a == .NU or isAffix(a) or a == .IS) return true;
            }
            if (a == .PR and isIdeographic(b)) return true; // LB23a
            if (isIdeographic(a) and b == .PO) return true;
            if (b == .OP and !item.wide and (isAlphabetic(a) or a == .NU)) return true;
            return a == .CP and !self.last.wide and (isAlphabetic(b) or b == .NU);
        }

        // LB25.
        fn joinedNumber(self: *Self, item: Item, end: usize) bool {
            const a = self.last.class;
            switch (item.class) {
                // A path in a URL can break before any segment, even a numeric one.
                .NU => return isAffix(a) or a == .HY or a == .IS or
                    (self.number == .open and !(a == .SY and self.url)),
                .PO, .PR => return self.number != .none,
                .OP => {
                    if (!isAffix(a)) return false;
                    const after, const next_end = self.peek(end);
                    if (after.class == .NU) return true;
                    return after.class == .IS and self.peek(next_end)[0].class == .NU;
                },
                else => return false,
            }
        }

        // LB26, LB27, LB28a, LB30a and LB30b.
        fn joinedSyllable(self: *Self, item: Item, end: usize) bool {
            const a = self.last.class;
            const b = item.class;
            switch (a) {
                .JL => if (isHangul(b) and b != .JT) return true,
                .JV, .H2 => if (b == .JV or b == .JT) return true,
                .JT, .H3 => if (b == .JT) return true,
                .RI => return b == .RI and self.odd_indicators,
                .EB => return b == .EM,
                .AP => return isSyllable(b),
                .VI => return isSyllable(self.before.class) and (b == .AK or b == .dotted_circle),
                else => {},
            }
            if (self.last.pictograph and b == .EM) return true;
            if (a == .PR and isHangul(b)) return true;
            if (isHangul(a) and b == .PO) return true;
            if (!isSyllable(a)) return false;
            return b == .VF or b == .VI or (isSyllable(b) and self.peek(end)[0].class == .VF);
        }
    };
}

fn isMark(c: Class) bool {
    return c == .CM or c == .ZWJ;
}

fn isAlphabetic(c: Class) bool {
    return switch (c) {
        .AL, .HL, .dotted_circle, .SA => true,
        else => false,
    };
}

fn isQuote(c: Class) bool {
    return switch (c) {
        .QU, .initial_quote, .final_quote => true,
        else => false,
    };
}

fn isIdeographic(c: Class) bool {
    return switch (c) {
        .ID, .EB, .EM => true,
        else => false,
    };
}

fn isHangul(c: Class) bool {
    return switch (c) {
        .JL, .JV, .JT, .H2, .H3 => true,
        else => false,
    };
}

fn isSyllable(c: Class) bool {
    return c == .AK or c == .AS or c == .dotted_circle;
}

fn isHyphen(c: Class) bool {
    return c == .HY or c == .HH;
}

fn isAffix(c: Class) bool {
    return c == .PR or c == .PO;
}

test "the word model and the Line_Break property agree on what is a mark" {
    for (0xe00..0x1800) |cp| {
        const letter = words.Letter.of(@intCast(cp)) orelse continue;
        try testing.expectEqual(class(@intCast(cp)) == .CM, letter.mark());
    }
}
