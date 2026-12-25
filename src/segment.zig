//! Unicode text segmentation from UAX #29.
//!
//! `isGraphemeBoundary`, `isWordBoundary`, and `isSentenceBoundary` answer
//! whether a boundary falls before `input[index]`. The iterators
//! `graphemes`, `words`, and `sentences` walk the same boundaries and return
//! slices of the input. Use an iterator to visit every boundary: a predicate
//! can have to look back over a long run, such as a row of flags.
//!
//! Each kind has a context: what its rules need to know about the text before
//! a position. `joins` holds the rules, once, for the predicate and the
//! iterator.
//!
//! The properties come from `auxiliary/GraphemeBreakProperty.txt`,
//! `auxiliary/WordBreakProperty.txt`, `auxiliary/SentenceBreakProperty.txt`,
//! `emoji/emoji-data.txt`, and the `InCB` property in
//! `DerivedCoreProperties.txt`.

const std = @import("std");

const tables = @import("tables.zig");

/// The Grapheme_Cluster_Break property.
pub const GraphemeBreak = tables.GraphemeBreak;
/// The Indic_Conjunct_Break property.
pub const InCb = tables.InCb;
/// The Sentence_Break property.
pub const SentenceBreak = tables.SentenceBreak;
/// The Word_Break property.
pub const WordBreak = tables.WordBreak;

/// The Grapheme_Cluster_Break property of `cp`.
pub fn graphemeBreak(cp: u21) GraphemeBreak {
    return graphemeData(cp).class;
}

/// The Word_Break property of `cp`.
pub fn wordBreak(cp: u21) WordBreak {
    return @fromBackingInt(tables.word.get(cp));
}

/// The Sentence_Break property of `cp`.
pub fn sentenceBreak(cp: u21) SentenceBreak {
    return @fromBackingInt(tables.sentence.get(cp));
}

/// The Indic_Conjunct_Break property of `cp`.
pub fn indicConjunctBreak(cp: u21) InCb {
    return graphemeData(cp).incb;
}

/// True when `cp` has the Extended_Pictographic property.
pub fn isExtendedPictographic(cp: u21) bool {
    return graphemeData(cp).pictographic;
}

/// The three properties the grapheme rules need, from one table lookup.
const GraphemeData = packed struct(u8) {
    class: GraphemeBreak,
    incb: InCb,
    pictographic: bool,
    _: u1,
};

fn graphemeData(cp: u21) GraphemeData {
    return @bitCast(tables.grapheme.get(cp));
}

/// True when there is a grapheme cluster boundary before `input[index]`. The
/// start and the end of the text are boundaries, unless it is empty.
pub fn isGraphemeBoundary(input: []const u21, index: usize) bool {
    return isBoundary(GraphemeContext, input, index);
}

/// True when there is a word boundary before `input[index]`. The start and the
/// end of the text are boundaries, unless it is empty.
pub fn isWordBoundary(input: []const u21, index: usize) bool {
    return isBoundary(WordContext, input, index);
}

/// True when there is a sentence boundary before `input[index]`. The start and
/// the end of the text are boundaries, unless it is empty.
pub fn isSentenceBoundary(input: []const u21, index: usize) bool {
    return isBoundary(SentenceContext, input, index);
}

/// Iterates grapheme clusters.
pub const Graphemes = Segments(GraphemeContext);
/// Iterates words, as UAX #29 defines them, not whitespace-separated words.
pub const Words = Segments(WordContext);
/// Iterates sentences.
pub const Sentences = Segments(SentenceContext);

pub fn graphemes(input: []const u21) Graphemes {
    return .init(input);
}

pub fn words(input: []const u21) Words {
    return .init(input);
}

pub fn sentences(input: []const u21) Sentences {
    return .init(input);
}

fn isBoundary(comptime Context: type, input: []const u21, index: usize) bool {
    if (index == 0 or index >= input.len) return input.len > 0;

    // Go back to a code point that settles what the rules for `next` read.
    const next = Context.property(input[index]);
    var start = index - 1;
    while (start > 0 and !Context.settles(Context.property(input[start]), next)) start -= 1;
    var context: Context = .start;
    for (input[start..index]) |cp| context.advance(Context.property(cp));
    return !context.joins(next, input[index..]);
}

/// Iterates the segments of one kind.
fn Segments(comptime Context: type) type {
    return struct {
        input: []const u21,
        index: usize,

        const Self = @This();

        /// An iterator over the segments of the input.
        pub fn init(input: []const u21) Self {
            return .{ .input = input, .index = 0 };
        }

        pub fn next(self: *Self) ?[]const u21 {
            if (self.index >= self.input.len) return null;
            const rest = self.input[self.index..];
            // The rules never look back past a boundary of their own kind,
            // except to count regional indicators, and a boundary among those
            // follows an even number. So each segment starts afresh.
            var context: Context = .start;
            context.advance(Context.property(rest[0]));
            const len = for (rest[1..], 1..) |cp, end| {
                const property = Context.property(cp);
                if (!context.joins(property, rest[end..])) break end;
                context.advance(property);
            } else rest.len;
            self.index += len;
            return rest[0..len];
        }
    };
}

const GraphemeContext = struct {
    previous: GraphemeBreak,
    /// GB9c: the text ends with `Linker Extend*`.
    conjunct: bool,
    /// GB11: the text ends with `Extended_Pictographic Extend*`, and then with
    /// one ZWJ.
    emoji: enum { none, pictograph, joiner },
    /// GB12, GB13: the text ends with an odd number of regional indicators.
    odd_indicators: bool,

    const property = graphemeData;

    const start: GraphemeContext = .{
        .previous = .Other,
        .conjunct = false,
        .emoji = .none,
        .odd_indicators = false,
    };

    /// Most rules read only `previous`.
    fn settles(data: GraphemeData, next: GraphemeData) bool {
        if (next.incb != .Consonant and !next.pictographic and
            next.class != .Regional_Indicator) return true;
        return switch (data.class) {
            .Extend, .ZWJ, .Regional_Indicator => false,
            else => true,
        };
    }

    fn advance(self: *GraphemeContext, data: GraphemeData) void {
        self.* = .{
            .previous = data.class,
            .conjunct = data.incb == .Linker or (data.incb == .Extend and self.conjunct),
            .emoji = if (data.pictographic)
                .pictograph
            else if (self.emoji != .pictograph)
                .none
            else switch (data.class) {
                .Extend => .pictograph,
                .ZWJ => .joiner,
                else => .none,
            },
            .odd_indicators = data.class == .Regional_Indicator and !self.odd_indicators,
        };
    }

    const plain: GraphemeData = .{
        .class = .Other,
        .incb = .None,
        .pictographic = false,
        ._ = 0,
    };

    fn joins(self: GraphemeContext, data: GraphemeData, _: []const u21) bool {
        // Most characters join nothing before them but a Prepend (GB9b).
        if (data == plain) return self.previous == .Prepend;

        const next = data.class;
        switch (self.previous) {
            // GB3, GB4
            .CR => return next == .LF,
            .LF, .Control => return false,
            else => {},
        }
        switch (next) {
            // GB5
            .CR, .LF, .Control => return false,
            // GB9, GB9a
            .Extend, .ZWJ, .SpacingMark => return true,
            else => {},
        }
        const same_syllable = switch (self.previous) {
            // GB6
            .L => next == .L or next == .V or next == .LV or next == .LVT,
            // GB7
            .LV, .V => next == .V or next == .T,
            // GB8
            .LVT, .T => next == .T,
            // GB9b
            .Prepend => true,
            else => false,
        };
        return same_syllable or
            // GB9c
            (self.conjunct and data.incb == .Consonant) or
            // GB11
            (self.emoji == .joiner and data.pictographic) or
            // GB12, GB13
            (self.odd_indicators and next == .Regional_Indicator);
        // GB999: otherwise, break.
    }
};

/// WB4 ignores Extend, Format, and ZWJ after another character, so the rules
/// after it see only the significant characters.
const WordContext = struct {
    /// The class of the last character, significant or not.
    previous: WordBreak,
    /// The last two significant classes.
    last: WordBreak,
    before_last: WordBreak,
    /// WB15, WB16: the text ends with an odd number of regional indicators.
    odd_indicators: bool,

    const property = wordBreak;

    /// No rule names Other, so it stands for the missing characters.
    const start: WordContext = .{
        .previous = .Other,
        .last = .Other,
        .before_last = .Other,
        .odd_indicators = false,
    };

    /// The rules read `before_last` only when punctuation is before a letter or
    /// a number.
    fn settles(class: WordBreak, next: WordBreak) bool {
        if (isWordIgnorable(next)) return true;
        return switch (class) {
            .Extend, .Format, .ZWJ, .Regional_Indicator => false,
            .MidLetter, .MidNum, .MidNumLet, .Single_Quote, .Double_Quote => {
                return !isAhLetter(next) and next != .Numeric;
            },
            else => true,
        };
    }

    fn advance(self: *WordContext, class: WordBreak) void {
        self.previous = class;
        if (isWordIgnorable(class)) return;
        self.before_last = self.last;
        self.last = class;
        self.odd_indicators = class == .Regional_Indicator and !self.odd_indicators;
    }

    /// `rest` starts with the character of class `next`.
    fn joins(self: WordContext, next: WordBreak, rest: []const u21) bool {
        switch (self.previous) {
            // WB3, WB3a
            .CR => return next == .LF,
            .LF, .Newline => return false,
            // WB3c
            .ZWJ => if (isExtendedPictographic(rest[0])) return true,
            // WB3d
            .WSegSpace => if (next == .WSegSpace) return true,
            else => {},
        }
        // WB4
        if (isWordIgnorable(next)) return true;

        const last = self.last;
        return switch (next) {
            // WB5, WB7, WB7c, WB10, WB13b
            .ALetter, .Hebrew_Letter => isAhLetter(last) or
                last == .Numeric or last == .ExtendNumLet or
                (isAhLetter(self.before_last) and isMidLetterQ(last)) or
                (next == .Hebrew_Letter and
                    self.before_last == .Hebrew_Letter and last == .Double_Quote),
            // WB8, WB9, WB11, WB13b
            .Numeric => last == .Numeric or isAhLetter(last) or last == .ExtendNumLet or
                (self.before_last == .Numeric and isMidNumQ(last)),
            // WB13, WB13b
            .Katakana => last == .Katakana or last == .ExtendNumLet,
            // WB13a
            .ExtendNumLet => isAhLetter(last) or
                last == .Numeric or last == .Katakana or last == .ExtendNumLet,
            // WB6, WB7a, WB7b, WB12
            .MidLetter, .MidNum, .MidNumLet, .Single_Quote, .Double_Quote => {
                if (last == .Hebrew_Letter and next == .Single_Quote) return true;
                const letters = isAhLetter(last) and isMidLetterQ(next);
                const numbers = last == .Numeric and isMidNumQ(next);
                const quote = last == .Hebrew_Letter and next == .Double_Quote;
                if (!letters and !numbers and !quote) return false;
                const after = nextSignificant(rest[1..]);
                return (letters and isAhLetter(after)) or
                    (numbers and after == .Numeric) or
                    (quote and after == .Hebrew_Letter);
            },
            // WB15, WB16
            .Regional_Indicator => self.odd_indicators,
            // WB3b, WB999
            else => false,
        };
    }

    fn nextSignificant(input: []const u21) WordBreak {
        for (input) |cp| {
            const class = wordBreak(cp);
            if (!isWordIgnorable(class)) return class;
        }
        return .Other;
    }
};

fn isWordIgnorable(value: WordBreak) bool {
    return value == .Extend or value == .Format or value == .ZWJ;
}

fn isAhLetter(value: WordBreak) bool {
    return value == .ALetter or value == .Hebrew_Letter;
}

fn isMidLetterQ(value: WordBreak) bool {
    return value == .MidLetter or value == .MidNumLet or value == .Single_Quote;
}

fn isMidNumQ(value: WordBreak) bool {
    return value == .MidNum or value == .MidNumLet or value == .Single_Quote;
}

/// SB5 ignores Extend and Format after another character, so the rules after
/// it see only the significant characters.
const SentenceContext = struct {
    /// The class of the last character, significant or not.
    previous: SentenceBreak,
    /// The last two significant classes.
    last: SentenceBreak,
    before_last: SentenceBreak,
    /// STerm or ATerm when the text ends with one and then `Close* Sp*`.
    terminator: SentenceBreak,

    const property = sentenceBreak;

    /// No rule names Other, so it stands for the missing characters.
    const start: SentenceContext = .{
        .previous = .Other,
        .last = .Other,
        .before_last = .Other,
        .terminator = .Other,
    };

    /// The rules read `before_last` only when an ATerm is before an Upper.
    fn settles(class: SentenceBreak, next: SentenceBreak) bool {
        if (isSentenceIgnorable(next)) return true;
        return switch (class) {
            .Extend, .Format, .Close, .Sp => false,
            .ATerm => next != .Upper,
            else => true,
        };
    }

    fn advance(self: *SentenceContext, class: SentenceBreak) void {
        self.previous = class;
        if (isSentenceIgnorable(class)) return;
        switch (class) {
            .STerm, .ATerm => self.terminator = class,
            .Sp => {},
            .Close => if (self.last == .Sp) {
                self.terminator = .Other;
            },
            else => self.terminator = .Other,
        }
        self.before_last = self.last;
        self.last = class;
    }

    /// `rest` starts with the character of class `next`.
    fn joins(self: SentenceContext, next: SentenceBreak, rest: []const u21) bool {
        switch (self.previous) {
            // SB3, SB4
            .CR => return next == .LF,
            .LF, .Sep => return false,
            else => {},
        }
        // SB5
        if (isSentenceIgnorable(next)) return true;
        // SB998
        if (self.terminator == .Other) return true;
        switch (next) {
            // SB8a, SB9, SB10
            .SContinue, .STerm, .ATerm, .Sp, .Sep, .CR, .LF => return true,
            // SB9
            .Close => if (self.last != .Sp) return true,
            // SB6
            .Numeric => if (self.last == .ATerm) return true,
            // SB7
            .Upper => if (self.last == .ATerm and
                (self.before_last == .Upper or self.before_last == .Lower)) return true,
            else => {},
        }
        // SB8, SB11
        return self.terminator == .ATerm and continuesLower(rest);
    }

    /// SB8: `( ¬(OLetter | Upper | Lower | ParaSep | SATerm) )* Lower`.
    fn continuesLower(input: []const u21) bool {
        for (input) |cp| switch (sentenceBreak(cp)) {
            .Lower => return true,
            .OLetter, .Upper, .Sep, .CR, .LF, .STerm, .ATerm => return false,
            else => {},
        };
        return false;
    }
};

fn isSentenceIgnorable(value: SentenceBreak) bool {
    return value == .Extend or value == .Format;
}

const testing = std.testing;

test "grapheme clusters" {
    var iterator = graphemes(&.{ 'a', 0x0301, 'b' });
    try testing.expectEqualSlices(u21, &.{ 'a', 0x0301 }, iterator.next().?);
    try testing.expectEqualSlices(u21, &.{'b'}, iterator.next().?);
    try testing.expectEqual(@as(?[]const u21, null), iterator.next());
}

test "emoji ZWJ sequence stays together" {
    const input = [_]u21{ 0x1F469, 0x200D, 0x1F4BB };
    try testing.expect(!isGraphemeBoundary(&input, 1));
    try testing.expect(!isGraphemeBoundary(&input, 2));
    var iterator = graphemes(&input);
    try testing.expectEqualSlices(u21, &input, iterator.next().?);
}

test "regional indicators pair" {
    const input = [_]u21{ 0x1F1FA, 0x1F1F8 };
    try testing.expect(!isGraphemeBoundary(&input, 1));
}

test "the iterator and the predicate agree on emoji with two joiners" {
    const input = [_]u21{ 0x1F600, 0x200D, 0x200D, 0x1F600 };
    try testing.expect(isGraphemeBoundary(&input, 3));
    var iterator = graphemes(&input);
    try testing.expectEqualSlices(u21, input[0..3], iterator.next().?);
    try testing.expectEqualSlices(u21, input[3..], iterator.next().?);
}

test "empty text has no boundaries" {
    try testing.expect(!isGraphemeBoundary(&.{}, 0));
    try testing.expect(!isWordBoundary(&.{}, 0));
    try testing.expect(!isSentenceBoundary(&.{}, 0));
    try testing.expect(isWordBoundary(&.{'a'}, 0));
    try testing.expect(isWordBoundary(&.{'a'}, 1));
}

test "words" {
    var iterator = words(&.{ 'h', 'e', 'l', 'l', 'o', ' ', 'w', 'o', 'r', 'l', 'd' });
    try testing.expectEqualSlices(u21, &.{ 'h', 'e', 'l', 'l', 'o' }, iterator.next().?);
    try testing.expectEqualSlices(u21, &.{' '}, iterator.next().?);
    try testing.expectEqualSlices(u21, &.{ 'w', 'o', 'r', 'l', 'd' }, iterator.next().?);
}

test "sentences" {
    var iterator = sentences(&.{ 'O', 'n', 'e', '.', ' ', 'T', 'w', 'o', '.' });
    try testing.expectEqualSlices(u21, &.{ 'O', 'n', 'e', '.', ' ' }, iterator.next().?);
    try testing.expectEqualSlices(u21, &.{ 'T', 'w', 'o', '.' }, iterator.next().?);
}
