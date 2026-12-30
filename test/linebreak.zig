//! Line breaking against examples written by hand, and what an iterator
//! promises about the text it has not read.

const std = @import("std");
const testing = std.testing;

const linebreak = @import("text").linebreak;

const rules: linebreak.Options = .{ .words = false };
const with_words: linebreak.Options = .{ .words = true };

/// Break the text the pieces make up, and expect the pieces again.
fn expectPieces(comptime options: linebreak.Options, expected: []const []const u8) !void {
    var buffer: [256]u8 = undefined;
    var text: std.ArrayList(u8) = .initBuffer(&buffer);
    for (expected) |piece| text.appendSliceAssumeCapacity(piece);
    var it: linebreak.Iterator(options) = .init(text.items);
    var start: usize = 0;
    for (expected) |piece| {
        const end = it.next() orelse return error.TooFewPieces;
        try testing.expectEqualStrings(piece, text.items[start..end]);
        start = end;
    }
    try testing.expectEqual(null, it.next());
}

test "UAX #14: words, numbers, hyphens and quotes" {
    try expectPieces(
        rules,
        &.{
            "Pay  ",
            "$(12.35) ",
            "for ",
            "50% ",
            "off, ",
            "e.g. ",
            "“two ",
            "words” ",
            "- ",
            "-x",
        },
    );
    try expectPieces(
        rules,
        &.{ "well-", "known ", "10–", "12 ", "a\u{a0}b ", "x\u{ad}", "y\u{200b}", "z\u{2060}!" },
    );
    try expectPieces(
        rules,
        &.{
            "e\u{301}\u{301}t ",
            "\u{301} ",
            "🇺🇸",
            "🇫🇷",
            "👍🏽",
            "👩\u{200d}🚀",
        },
    );
}

test "UAX #14: East Asian text breaks between characters but not around their punctuation" {
    try expectPieces(rules, &.{ "中", "文", "「排", "版」、", "很", "长。" });
    try expectPieces(rules, &.{ "キャッ", "ト・", "コー", "ド", "G", "（10）" });
    try expectPieces(rules, &.{ "一", "“二", "三”", "四 ", "“five” ", "六" });
}

test "a URL breaks after every slash, a date does not" {
    try expectPieces(
        rules,
        &.{ "https://", "a.example/", "2024/", "05/", "b-", "c?", "d=1&e=2 ", "1/2/2024" },
    );
}

test "a URL ends at white space" {
    for ([_][]const u8{ "\n", "\r\n", "\t", "\u{200b}", "\u{3000}" }) |space| {
        var buffer: [64]u8 = undefined;
        const input = try std.fmt.bufPrint(&buffer, "https://a.example{s}24/7", .{space});
        var it: linebreak.Iterator(rules) = .init(input);
        try testing.expectEqual(8, it.next());
        try testing.expectEqual(17 + space.len, it.next());
        try testing.expectEqual(input.len, it.next());
        try testing.expectEqual(null, it.next());
    }
}

test "regional indicator runs pair from the start and reset on other text" {
    try expectPieces(rules, &.{ "🇦🇧", "🇨🇩", "🇪" });
    try expectPieces(rules, &.{ "🇦🇧", "a", "🇨🇩" });
    // A combining mark belongs to the regional indicator before it, and does
    // not reset the pair count (LB9, LB30a).
    try expectPieces(rules, &.{ "🇦\u{0301}🇧", "🇨" });
}

test "a limit past the end finds the end, then null" {
    var it: linebreak.Iterator(rules) = .init("a");
    try testing.expectEqual(1, it.nextBefore(2));
    try testing.expectEqual(null, it.nextBefore(2));
    var empty: linebreak.Iterator(rules) = .init("");
    try testing.expectEqual(null, empty.nextBefore(1));
}

test "nextBefore matches next as the limit rises through UTF-8" {
    for ([_][]const u8{
        "",
        "a",
        "aé中 b",
        "https://a.example/24/7",
        "ภาษาไทยไม่มีช่องว่าง",
    }) |text| {
        var full: linebreak.Iterator(rules) = .init(text);
        var expected: [64]usize = undefined;
        var expected_count: usize = 0;
        while (full.next()) |end| : (expected_count += 1) expected[expected_count] = end;

        var it: linebreak.Iterator(rules) = .init(text);
        var got: [64]usize = undefined;
        var got_count: usize = 0;
        for (0..text.len + 2) |limit| {
            while (it.nextBefore(limit)) |end| : (got_count += 1) got[got_count] = end;
        }
        try testing.expectEqualSlices(usize, expected[0..expected_count], got[0..got_count]);
    }
}

test "Thai, Lao, Khmer and Burmese break between words" {
    try expectPieces(
        with_words,
        &.{
            "ภาษา",
            "ไทย",
            "ไม่มี",
            "ช่อง",
            "ว่าง",
            "คำ",
        },
    );
    try expectPieces(with_words, &.{ "ພາສາ", "ລາວ ", "ບໍ່ມີ" });
    try expectPieces(
        with_words,
        &.{
            "មិន",
            "មាន",
            "ចន្លោះ",
            "រវាង",
            "ពាក្យ",
            "ទេ",
        },
    );
    try expectPieces(
        with_words,
        &.{
            "မြန်မာ",
            "စာ",
            "တွင်",
            "စကားလုံး",
            "များ",
        },
    );
}

test "characters around a word decide before its letters do" {
    // The first pair is one word, the second is two.
    try expectPieces(with_words, &.{ "ภา\u{200b}", "ษา" });
    try expectPieces(with_words, &.{"ภาษา\u{2060}ไทย\u{a0}ไม่มี"});
    try expectPieces(with_words, &.{ "“ภาษา", "ไทย” ", "(ไม่มี)" });
    try expectPieces(with_words, &.{ "ภาษาlaoภาษา", "ไทย31ๆ" });
}

test "without the weights, only the rules break these languages" {
    try expectPieces(
        rules,
        &.{"ภาษาไทยไม่มีช่องว่างคำ"},
    );
    try expectPieces(rules, &.{ "ພາສາລາວ ", "ບໍ່ມີ" });
    try expectPieces(rules, &.{ "ภา\u{200b}", "ษา31ๆ" });
}

test "a class stands for the rules, not only for the property" {
    // LB1: a small kana starts no line, and an ideograph no one has assigned
    // breaks like any other.
    try testing.expectEqual(.NS, linebreak.class('ょ'));
    try testing.expectEqual(.ID, linebreak.class(0x3FFFD));
    try testing.expectEqual(.AL, linebreak.class(0xD800));
}

test "text past reach never changes an earlier break" {
    var rng: std.Random.DefaultPrng = .init(0x5a);
    const random = rng.random();
    const letters = [_][]const u8{
        "ก",
        "า",
        "ไ",
        "ມ",
        "ី",
        "ក",
        "្",
        "မ",
        " ",
        "\u{200b}",
        "a",
        "1",
    };
    const parts = letters ++ [_][]const u8{ ".", ")", "\u{301}", "\u{200d}", "”", "“", "界" };
    for (0..20_000) |_| {
        var buffers: [2][64]u8 = undefined;
        var texts: [2]std.ArrayList(u8) = .{ .initBuffer(&buffers[0]), .initBuffer(&buffers[1]) };
        const shared = random.intRangeAtMost(usize, 1, 12);
        for (0..shared) |_| {
            const part = parts[random.uintLessThan(usize, parts.len)];
            for (&texts) |*text| text.appendSliceAssumeCapacity(part);
        }
        const same = texts[0].items.len;
        for (&texts) |*text| {
            for (0..random.uintLessThan(usize, 6)) |_| {
                text.appendSliceAssumeCapacity(parts[random.uintLessThan(usize, parts.len)]);
            }
        }
        var a: linebreak.Iterator(with_words) = .init(texts[0].items);
        var b: linebreak.Iterator(with_words) = .init(texts[1].items);
        while (true) {
            const end = a.next();
            if (a.reach > same or end == null) break;
            const other = b.next();
            if (end.? < same) {
                try testing.expectEqual(end, other);
                continue;
            }
            // Where the shared text ends, the other one can go on.
            try testing.expect(other == null or other.? >= same);
            break;
        }
    }
}

test "a copy resumes with the context of the text before it" {
    // A quote that opened before a space still holds the word after it.
    var it: linebreak.Iterator(rules) = .init("a “ b c");
    try testing.expectEqual(2, it.next());
    var copy = it;
    try testing.expectEqual(8, copy.next());
    try testing.expectEqual(8, it.next());
    try testing.expectEqual(9, it.next());
}
