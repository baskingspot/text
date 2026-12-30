//! `text.segment` against a second implementation of UAX #29.
//!
//! The reference takes one position and applies the annex's rules to it in
//! order, one block per rule, scanning the text anew for each. It shares only
//! the property lookups with the package. The UCD's test files check the
//! reference itself.

const std = @import("std");
const Allocator = std.mem.Allocator;
const testing = std.testing;

const text = @import("text");
const segment = text.segment;
const unicode = text.unicode;

const generate = @import("generate.zig");

/// The rules of section 3.1.1, for extended grapheme clusters.
fn referenceGrapheme(input: []const u21, index: usize) bool {
    // GB1: sot ÷ Any. GB2: Any ÷ eot
    if (index == 0 or index == input.len) return true;
    const before = segment.graphemeBreak(input[index - 1]);
    const after = segment.graphemeBreak(input[index]);

    // GB3: CR × LF
    if (before == .CR and after == .LF) return false;

    // GB4: (Control | CR | LF) ÷
    if (before == .Control or before == .CR or before == .LF) return true;

    // GB5: ÷ (Control | CR | LF)
    if (after == .Control or after == .CR or after == .LF) return true;

    // GB6: L × (L | V | LV | LVT)
    if (before == .L and
        (after == .L or after == .V or after == .LV or after == .LVT)) return false;

    // GB7: (LV | V) × (V | T)
    if ((before == .LV or before == .V) and (after == .V or after == .T)) return false;

    // GB8: (LVT | T) × T
    if ((before == .LVT or before == .T) and after == .T) return false;

    // GB9: × (Extend | ZWJ)
    if (after == .Extend or after == .ZWJ) return false;

    // GB9a: × SpacingMark
    if (after == .SpacingMark) return false;

    // GB9b: Prepend ×
    if (before == .Prepend) return false;

    // GB9c: \p{InCB=Linker} \p{InCB=Extend}* × \p{InCB=Consonant}
    if (segment.indicConjunctBreak(input[index]) == .Consonant) {
        var start = index;
        while (start > 0 and segment.indicConjunctBreak(input[start - 1]) == .Extend) start -= 1;
        if (start > 0 and segment.indicConjunctBreak(input[start - 1]) == .Linker) return false;
    }

    // GB11: \p{Extended_Pictographic} Extend* ZWJ × \p{Extended_Pictographic}
    if (before == .ZWJ and segment.isExtendedPictographic(input[index])) {
        var start = index - 1;
        while (start > 0 and segment.graphemeBreak(input[start - 1]) == .Extend) start -= 1;
        if (start > 0 and segment.isExtendedPictographic(input[start - 1])) return false;
    }

    // GB12: sot (RI RI)* RI × RI. GB13: [^RI] (RI RI)* RI × RI
    if (after == .Regional_Indicator) {
        var start = index;
        while (start > 0 and
            segment.graphemeBreak(input[start - 1]) == .Regional_Indicator) start -= 1;
        if ((index - start) % 2 == 1) return false;
    }

    // GB999: Any ÷ Any
    return true;
}

/// The rules of section 4.1.1, with WB4 rewritten as section 6.2 describes:
/// every value after WB4 stands for `value (Extend | Format | ZWJ)*`, except
/// the last one on the right of the break symbol.
fn referenceWord(input: []const u21, index: usize) bool {
    // WB1: sot ÷ Any. WB2: Any ÷ eot
    if (index == 0 or index == input.len) return true;
    const before = segment.wordBreak(input[index - 1]);
    const after = segment.wordBreak(input[index]);

    // WB3: CR × LF
    if (before == .CR and after == .LF) return false;

    // WB3a: (Newline | CR | LF) ÷
    if (before == .Newline or before == .CR or before == .LF) return true;

    // WB3b: ÷ (Newline | CR | LF)
    if (after == .Newline or after == .CR or after == .LF) return true;

    // WB3c: ZWJ × \p{Extended_Pictographic}
    if (before == .ZWJ and segment.isExtendedPictographic(input[index])) return false;

    // WB3d: WSegSpace × WSegSpace
    if (before == .WSegSpace and after == .WSegSpace) return false;

    // WB4: ¬(Newline | CR | LF) × (Extend | Format | ZWJ)
    if (isIgnoredInWords(after)) return false;

    // What each rule below reads: the two values left of the position, and
    // the two right of it.
    const left_index = wordValueBefore(input, index);
    const left = wordAt(input, left_index);
    const left2 = wordAt(input, if (left_index) |at| wordValueBefore(input, at) else null);
    const right = after;
    const right2 = wordAt(input, wordValueAfter(input, index));

    // WB5: AHLetter × AHLetter
    if (isAhLetter(left) and isAhLetter(right)) return false;

    // WB6: AHLetter × (MidLetter | MidNumLetQ) AHLetter
    if (isAhLetter(left) and
        (right == .MidLetter or isMidNumLetQ(right)) and isAhLetter(right2)) return false;

    // WB7: AHLetter (MidLetter | MidNumLetQ) × AHLetter
    if (isAhLetter(left2) and
        (left == .MidLetter or isMidNumLetQ(left)) and isAhLetter(right)) return false;

    // WB7a: Hebrew_Letter × Single_Quote
    if (left == .Hebrew_Letter and right == .Single_Quote) return false;

    // WB7b: Hebrew_Letter × Double_Quote Hebrew_Letter
    if (left == .Hebrew_Letter and
        right == .Double_Quote and right2 == .Hebrew_Letter) return false;

    // WB7c: Hebrew_Letter Double_Quote × Hebrew_Letter
    if (left2 == .Hebrew_Letter and
        left == .Double_Quote and right == .Hebrew_Letter) return false;

    // WB8: Numeric × Numeric
    if (left == .Numeric and right == .Numeric) return false;

    // WB9: AHLetter × Numeric
    if (isAhLetter(left) and right == .Numeric) return false;

    // WB10: Numeric × AHLetter
    if (left == .Numeric and isAhLetter(right)) return false;

    // WB11: Numeric (MidNum | MidNumLetQ) × Numeric
    if (left2 == .Numeric and
        (left == .MidNum or isMidNumLetQ(left)) and right == .Numeric) return false;

    // WB12: Numeric × (MidNum | MidNumLetQ) Numeric
    if (left == .Numeric and
        (right == .MidNum or isMidNumLetQ(right)) and right2 == .Numeric) return false;

    // WB13: Katakana × Katakana
    if (left == .Katakana and right == .Katakana) return false;

    // WB13a: (AHLetter | Numeric | Katakana | ExtendNumLet) × ExtendNumLet
    if ((isAhLetter(left) or left == .Numeric or left == .Katakana or left == .ExtendNumLet) and
        right == .ExtendNumLet) return false;

    // WB13b: ExtendNumLet × (AHLetter | Numeric | Katakana)
    if (left == .ExtendNumLet and
        (isAhLetter(right) or right == .Numeric or right == .Katakana)) return false;

    // WB15: sot (RI RI)* RI × RI. WB16: [^RI] (RI RI)* RI × RI
    // An ignored character belongs to the RI before it, so it is not the
    // `[^RI]` that starts a new count.
    if (right == .Regional_Indicator) {
        var count: usize = 0;
        var at = left_index;
        while (wordAt(input, at) == .Regional_Indicator) : (count += 1) {
            at = wordValueBefore(input, at.?);
        }
        if (count % 2 == 1) return false;
    }

    // WB999: Any ÷ Any
    return true;
}

/// The start of the `value (Extend | Format | ZWJ)*` that ends before `index`.
fn wordValueBefore(input: []const u21, index: usize) ?usize {
    var at = index;
    while (at > 0) {
        at -= 1;
        if (!isIgnoredInWords(segment.wordBreak(input[at]))) return at;
    }
    return null;
}

/// The value after the `value (Extend | Format | ZWJ)*` that starts at `index`.
fn wordValueAfter(input: []const u21, index: usize) ?usize {
    for (input[index + 1 ..], index + 1..) |cp, at| {
        if (!isIgnoredInWords(segment.wordBreak(cp))) return at;
    }
    return null;
}

/// `Other`, which no rule names, stands for the edges of the text.
fn wordAt(input: []const u21, index: ?usize) segment.WordBreak {
    return segment.wordBreak(input[index orelse return .Other]);
}

fn isIgnoredInWords(value: segment.WordBreak) bool {
    return value == .Extend or value == .Format or value == .ZWJ;
}

fn isAhLetter(value: segment.WordBreak) bool {
    return value == .ALetter or value == .Hebrew_Letter;
}

fn isMidNumLetQ(value: segment.WordBreak) bool {
    return value == .MidNumLet or value == .Single_Quote;
}

/// The rules of section 5.1.1, with SB5 rewritten as section 6.2 describes:
/// every value after SB5 stands for `value (Extend | Format)*`, except in a
/// negation and in the last one on the right of the break symbol. SB5 does
/// not apply after ParaSep, so that takes no ignored characters either.
fn referenceSentence(input: []const u21, index: usize) bool {
    // SB1: sot ÷ Any. SB2: Any ÷ eot
    if (index == 0 or index == input.len) return true;
    const before = segment.sentenceBreak(input[index - 1]);
    const after = segment.sentenceBreak(input[index]);

    // SB3: CR × LF
    if (before == .CR and after == .LF) return false;

    // SB4: ParaSep ÷
    if (isParaSep(before)) return true;

    // SB5: ¬ParaSep × (Extend | Format)
    if (isIgnoredInSentences(after)) return false;

    // SB6: ATerm × Numeric
    {
        const start = skipIgnoredBefore(input, index);
        if (sentenceBefore(input, start) == .ATerm and after == .Numeric) return false;
    }

    // SB7: (Upper | Lower) ATerm × Upper
    {
        const end = skipIgnoredBefore(input, index);
        if (sentenceBefore(input, end) == .ATerm and after == .Upper) {
            const start = skipIgnoredBefore(input, end - 1);
            const letter = sentenceBefore(input, start);
            if (letter == .Upper or letter == .Lower) return false;
        }
    }

    // SB8: ATerm Close* Sp* × ( ¬(OLetter | Upper | Lower | ParaSep | SATerm) )* Lower
    {
        const start = skipBefore(input, skipBefore(input, index, .Sp), .Close);
        if (sentenceBefore(input, start) == .ATerm) {
            var end = index;
            while (end < input.len) : (end += 1) {
                const value = segment.sentenceBreak(input[end]);
                if (value == .OLetter or value == .Upper or value == .Lower or
                    isParaSep(value) or isSaTerm(value)) break;
            }
            if (end < input.len and segment.sentenceBreak(input[end]) == .Lower) return false;
        }
    }

    // SB8a: SATerm Close* Sp* × (SContinue | SATerm)
    {
        const start = skipBefore(input, skipBefore(input, index, .Sp), .Close);
        if (isSaTerm(sentenceBefore(input, start)) and
            (after == .SContinue or isSaTerm(after))) return false;
    }

    // SB9: SATerm Close* × (Close | Sp | ParaSep)
    {
        const start = skipBefore(input, index, .Close);
        if (isSaTerm(sentenceBefore(input, start)) and
            (after == .Close or after == .Sp or isParaSep(after))) return false;
    }

    // SB10: SATerm Close* Sp* × (Sp | ParaSep)
    {
        const start = skipBefore(input, skipBefore(input, index, .Sp), .Close);
        if (isSaTerm(sentenceBefore(input, start)) and
            (after == .Sp or isParaSep(after))) return false;
    }

    // SB11: SATerm Close* Sp* ParaSep? ÷
    // SB4 has already broken after a ParaSep.
    {
        const start = skipBefore(input, skipBefore(input, index, .Sp), .Close);
        if (isSaTerm(sentenceBefore(input, start))) return true;
    }

    // SB998: Any × Any
    return false;
}

/// The start of the `(Extend | Format)*` that ends at `end`.
fn skipIgnoredBefore(input: []const u21, end: usize) usize {
    var start = end;
    while (start > 0 and
        isIgnoredInSentences(segment.sentenceBreak(input[start - 1]))) start -= 1;
    return start;
}

/// The end of what precedes `(value (Extend | Format)*)*`, without the
/// ignored characters that belong to it.
fn skipBefore(input: []const u21, end: usize, value: segment.SentenceBreak) usize {
    var start = skipIgnoredBefore(input, end);
    while (sentenceBefore(input, start) == value) start = skipIgnoredBefore(input, start - 1);
    return start;
}

/// `Other`, which no rule names, stands for the start of the text.
fn sentenceBefore(input: []const u21, index: usize) segment.SentenceBreak {
    return if (index == 0) .Other else segment.sentenceBreak(input[index - 1]);
}

fn isIgnoredInSentences(value: segment.SentenceBreak) bool {
    return value == .Extend or value == .Format;
}

fn isParaSep(value: segment.SentenceBreak) bool {
    return value == .Sep or value == .CR or value == .LF;
}

fn isSaTerm(value: segment.SentenceBreak) bool {
    return value == .STerm or value == .ATerm;
}

test "the reference passes the UCD test files" {
    try expectReference(@embedFile("GraphemeBreakTest.txt"), referenceGrapheme);
    try expectReference(@embedFile("WordBreakTest.txt"), referenceWord);
    try expectReference(@embedFile("SentenceBreakTest.txt"), referenceSentence);
}

/// `÷ 0020 × 0308 ÷ 0020 ÷`: a boundary or its absence around each code point.
fn expectReference(data: []const u8, comptime reference: Predicate) !void {
    var input: std.ArrayList(u21) = .empty;
    defer input.deinit(testing.allocator);
    var boundaries: std.ArrayList(bool) = .empty;
    defer boundaries.deinit(testing.allocator);

    var lines = std.mem.splitScalar(u8, data, '\n');
    while (lines.next()) |line| {
        errdefer std.debug.print("{s}\n", .{line});
        input.clearRetainingCapacity();
        boundaries.clearRetainingCapacity();

        const end = std.mem.findScalar(u8, line, '#') orelse line.len;
        var tokens = std.mem.tokenizeAny(u8, line[0..end], " \t\r");
        while (tokens.next()) |token| {
            if (std.mem.eql(u8, token, "÷")) {
                try boundaries.append(testing.allocator, true);
            } else if (std.mem.eql(u8, token, "×")) {
                try boundaries.append(testing.allocator, false);
            } else {
                try input.append(testing.allocator, try std.fmt.parseInt(u21, token, 16));
            }
        }
        for (boundaries.items, 0..) |expected, index| {
            errdefer std.debug.print("at {d}: ", .{index});
            try testing.expectEqual(expected, reference(input.items, index));
        }
    }
}

const Predicate = fn (input: []const u21, index: usize) bool;

/// Compares a predicate and its iterator with the reference.
///
/// The iterator runs from every boundary, and the rest of the text must split
/// there as it does in the whole. That holds for all three kinds: what a rule
/// matches left of its break symbol never spans a boundary of the same kind,
/// except the count of regional indicators, and a boundary inside a run of
/// those follows an even number.
///
/// Whether empty text has a boundary at 0 is not checked.
fn agrees(
    comptime isBoundary: Predicate,
    comptime iterate: anytype,
    comptime reference: Predicate,
) generate.Check {
    return struct {
        fn check(allocator: Allocator, input: []const u21) !bool {
            var empty = iterate(input[input.len..]);
            if (empty.next() != null) return false;

            const boundaries = try allocator.alloc(bool, input.len + 1);
            for (boundaries, 0..) |*boundary, index| boundary.* = reference(input, index);
            for (boundaries, 0..) |boundary, index| {
                if (input.len > 0 and isBoundary(input, index) != boundary) return false;
            }

            for (boundaries[0..input.len], 0..) |boundary, first| {
                if (!boundary) continue;
                var iterator = iterate(input[first..]);
                var start = first;
                while (iterator.next()) |piece| {
                    if (start == input.len) return false;
                    const end = std.mem.findScalarPos(bool, boundaries, start + 1, true).?;
                    if (piece.ptr != input[start..].ptr or piece.len != end - start) return false;
                    start = end;
                }
                if (start != input.len) return false;
            }
            return true;
        }
    }.check;
}

const words_agree = agrees(segment.isWordBoundary, segment.words, referenceWord);
const sentences_agree = agrees(segment.isSentenceBoundary, segment.sentences, referenceSentence);

/// Compares everything that finds a grapheme boundary with the reference, at
/// every byte of the text. As in `agrees`, a boundary starts the rest afresh.
fn graphemesAgree(allocator: Allocator, code_points: []const u21) !bool {
    var bytes: std.ArrayList(u8) = .empty;
    // Whether a code point starts at this byte, and whether a cluster does.
    var starts: std.ArrayList(enum { inside, joined, boundary }) = .empty;
    for (code_points, 0..) |cp, index| {
        var buffer: [4]u8 = undefined;
        const len = try std.unicode.utf8Encode(cp, &buffer);
        try bytes.appendSlice(allocator, buffer[0..len]);
        try starts.append(
            allocator,
            if (referenceGrapheme(code_points, index)) .boundary else .joined,
        );
        try starts.appendNTimes(allocator, .inside, len - 1);
    }
    const input = bytes.items;
    try starts.append(allocator, .boundary);

    if (segment.isGraphemeBoundary(input, input.len + 1)) return false;
    var previous: usize = 0;
    for (starts.items, 0..) |kind, index| {
        const boundary = kind == .boundary;
        if (input.len > 0 and segment.isGraphemeBoundary(input, index) != boundary) return false;
        if (kind == .inside) continue;

        const next = for (starts.items[index..], index..) |other, end| {
            if (end > index and other == .boundary) break end;
        } else input.len;
        if (segment.nextGraphemeBoundary(input, index) != next) return false;
        if (segment.previousGraphemeBoundary(input, index) != previous) return false;
        const repaired = segment.repairGraphemes(input[0..index], input[index..]);
        if (repaired != if (boundary) 0 else next - index) return false;
        if (!boundary) continue;

        if (segment.graphemeEnd(input, index) != next) return false;
        if (segment.graphemeStart(input, index) != previous) return false;
        previous = index;

        var iterator = segment.graphemes(input[index..]);
        var start = index;
        while (iterator.next()) |cluster| : (start += cluster.len) {
            if (start == input.len or cluster.ptr != input[start..].ptr) return false;
            const end = start + cluster.len;
            if (starts.items[end] != .boundary) return false;
            for (starts.items[start + 1 .. end]) |other| if (other == .boundary) return false;
        }
        if (start != input.len or iterator.next() != null) return false;
    }
    return true;
}

/// The first code point of each combination of the properties the rules read.
fn representatives(allocator: Allocator, comptime properties: anytype) ![]const u21 {
    var seen: [1024]bool = @splat(false);
    var found: std.ArrayList(u21) = .empty;
    errdefer found.deinit(allocator);
    for (0..0x110000) |cp| {
        if (unicode.isSurrogate(@intCast(cp))) continue;
        const key = properties(@intCast(cp));
        if (seen[key]) continue;
        seen[key] = true;
        try found.append(allocator, @intCast(cp));
    }
    return found.toOwnedSlice(allocator);
}

fn graphemeProperties(cp: u21) usize {
    const class: usize = @backingInt(segment.graphemeBreak(cp));
    const incb: usize = @backingInt(segment.indicConjunctBreak(cp));
    return class * 8 + incb * 2 + @intFromBool(segment.isExtendedPictographic(cp));
}

fn wordProperties(cp: u21) usize {
    const class: usize = @backingInt(segment.wordBreak(cp));
    return class * 2 + @intFromBool(segment.isExtendedPictographic(cp));
}

fn sentenceProperties(cp: u21) usize {
    return @backingInt(segment.sentenceBreak(cp));
}

test "graphemes: every property combination" {
    const alphabet = try representatives(testing.allocator, graphemeProperties);
    defer testing.allocator.free(alphabet);
    try generate.exhaustive(graphemesAgree, alphabet, 3);
    try generate.random(graphemesAgree, alphabet, 12, 2000);
}

test "graphemes: emoji, flags, Hangul, and conjuncts" {
    // GB11: a pictograph, ZWJ, and an Extend with and without InCB.
    try generate.exhaustive(graphemesAgree, &.{ 0x1F600, 0x200D, 0x0308, 0x200C, 'a' }, 5);
    // GB9c: a consonant, a linker, and an Extend that InCB has and one it
    // does not.
    try generate.exhaustive(graphemesAgree, &.{ 0x0915, 0x094D, 0x0308, 0x200C }, 6);
    // GB12: a run of every length, since a random one is seldom long.
    try generate.exhaustive(graphemesAgree, &.{0x1F1E6}, 40);

    // Pictographs, a skin tone, ZWJ, and what may stand among them.
    try generate.random(graphemesAgree, &.{
        0x1F600, 0x2764, 0x1F600, 0x200D, 0x200D, 0x1F3FB, 0x0308, 'a', 0x0903, 0x0600,
    }, 16, 1000);
    // Regional indicators, and what may interrupt a run of them.
    try generate.random(graphemesAgree, &.{
        0x1F1E6, 0x1F1E7, 0x1F1E8, 0x1F1E9, 0x1F1EA, 0x1F1EB, 0x0308, 0x0600, 'a',
    }, 32, 400);
    // L, V, T, LV, LVT.
    try generate.random(graphemesAgree, &.{
        0x1100, 0x1160, 0x11A8, 0xAC00, 0xAC01, 0x0308, 0x0600,
    }, 16, 500);
    // Consonants, linkers, and each kind of Extend between them.
    try generate.random(graphemesAgree, &.{
        0x0915, 0x0995, 0x094D, 0x094D, 0x09CD, 0x0308, 0x200D, 0x200C, 0x0903, 'a',
    }, 16, 1000);
}

test "clusters are emoji by selector, by sequence, then by default" {
    for ([_][]const u8{
        "😀",
        "⌚",
        "❤\u{fe0f}",
        "©\u{fe0f}",
        "1\u{fe0f}\u{20e3}",
        "🇯🇵",
        "🇯",
        "✌🏽",
        "🏽",
        "❤\u{200d}🔥",
        "👩‍🚀",
        "😀\u{fe0f}",
        "🏴\u{e0067}\u{e007f}",
    }) |cluster| {
        errdefer std.debug.print("{s}\n", .{cluster});
        try testing.expectEqual(cluster.len, segment.graphemeEnd(cluster, 0));
        try testing.expect(segment.isEmoji(cluster));
    }
    for ([_][]const u8{
        "❤",
        "❤\u{fe0e}",
        "😀\u{fe0e}",
        "©",
        "™",
        "1",
        "1\u{20e3}",
        "☎",
        "→",
        "中",
        "中\u{fe0f}",
        "a\u{fe0f}",
        "e\u{301}",
        "\u{200d}",
        "\r\n",
        "\u{fe0f}",
    }) |cluster| {
        errdefer std.debug.print("{s}\n", .{cluster});
        try testing.expect(!segment.isEmoji(cluster));
    }
}

test "words: every property combination" {
    const alphabet = try representatives(testing.allocator, wordProperties);
    defer testing.allocator.free(alphabet);
    try generate.exhaustive(words_agree, alphabet, 3);
    try generate.random(words_agree, alphabet, 12, 2000);
}

test "words: punctuation, quotes, and flags among ignored characters" {
    // WB6 to WB7c, then WB11 and WB12: a middle, and an ignored character on
    // either side of it.
    try generate.exhaustive(words_agree, &.{ 'a', 0x05D0, ':', '\'', '"', 0x0308 }, 5);
    try generate.exhaustive(words_agree, &.{ 'a', '1', ',', '.', 0x00AD }, 5);
    // WB15: a run of every length, then every short one with ignored characters.
    try generate.exhaustive(words_agree, &.{0x1F1E6}, 40);
    try generate.exhaustive(words_agree, &.{ 0x1F1E6, 0x200D }, 9);

    try generate.random(words_agree, &.{
        'a', 0x05D0, 0x05D0, '1', '1', ':', ',', '.', '\'', '"', 0x0308, 0x00AD, 0x200D,
    }, 16, 1500);
    try generate.random(words_agree, &.{
        'a', '1', 0x30A2, '_', '_', '.', 0x0308, 0x200D, 0x1F600, ' ', ' ', '\n',
    }, 16, 1000);
    try generate.random(words_agree, &.{
        0x1F1E6, 0x1F1E7, 0x1F1E8, 0x1F1E9, 0x1F1EA, 0x0308, 0x00AD, 0x200D, 'a',
    }, 32, 300);
}

test "sentences: every property value" {
    const alphabet = try representatives(testing.allocator, sentenceProperties);
    defer testing.allocator.free(alphabet);
    try generate.exhaustive(sentences_agree, alphabet, 3);
    try generate.random(sentences_agree, alphabet, 12, 2000);
}

test "sentences: what follows a terminator" {
    // SB7 and SB8: each value that ends the lookahead, after a `+` that does
    // not, and a lookahead that runs long.
    try generate.exhaustive(sentences_agree, &.{
        '.', '?', '+', 'a', 'A', 0x05D0, 0x0085, '\r', '\n', 0x0308,
    }, 4);
    try generate.exhaustive(sentences_agree, &.{ '.', '+', 'a' }, 7);
    // SB8a to SB11: `Close* Sp*` in and out of order.
    try generate.exhaustive(sentences_agree, &.{ '?', ')', ' ', 0x00AD, 'A' }, 5);

    try generate.random(sentences_agree, &.{
        '.', '.', '?', ')', '"', ' ', ' ', 0x0308, 0x00AD, 'a', 'A', '1', ',', '-',
    }, 16, 1500);
    try generate.random(sentences_agree, &.{
        '.', '.', '?', ')', ' ', 0x0308, 'a', 'A', 0x05D0, '+', '\r', '\n', 0x2029,
    }, 16, 1000);
}

test "after a repair, clusters settle at a boundary both texts have" {
    const left = "🇯";
    const right = "🇯🇵🇫🇷!"; // Alone: 8, 16, 17. After the edit: 4, 12, 16, 17.
    var end = segment.repairGraphemes(left, right);
    try testing.expectEqual(4, end);
    while (!segment.isGraphemeBoundary(right, end)) {
        end = segment.graphemeEnd(left ++ right, left.len + end) - left.len;
    }
    try testing.expectEqual(16, end);
}
