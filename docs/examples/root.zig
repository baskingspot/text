//! Tests for the guide's examples.

const std = @import("std");
const testing = std.testing;

const text = @import("text");

const rules: text.linebreak.Options = .{ .words = false };

test "character data" {
    const unicode = text.unicode;

    try testing.expectEqual(unicode.Category.Lu, unicode.category('A'));
    try testing.expectEqual(unicode.Script.Greek, unicode.script(0x03B1));
    try testing.expectEqualStrings("Latn", &unicode.scriptCode(.Latin));
    try testing.expectEqual(unicode.JoiningType.R, unicode.joiningType(0x0627));
    try testing.expectEqual(
        unicode.VerticalOrientation.upright,
        unicode.verticalOrientation(0x6F22),
    );
    try testing.expect(unicode.isIdStart('A'));
    try testing.expect(!unicode.isIdStart('_'));
    try testing.expect(unicode.isIdContinue('_'));
    try testing.expect(unicode.isWhiteSpace(0x00A0));
    try testing.expect(!unicode.isWhiteSpace(0x200B));
    try testing.expectEqualStrings("18.0.0", unicode.version);

    const latin = unicode.blockRange(.Basic_Latin) orelse return error.NoBlock;
    try testing.expectEqual(@as(u21, 0x007F), latin.end);
}

test "case mapping" {
    const gpa = testing.allocator;
    const unicode = text.unicode;

    var buf: [3]u21 = undefined;
    try testing.expectEqualSlices(u21, &.{ 'S', 'S' }, unicode.toUpperFull(0x00DF, &buf));

    const upper = try unicode.upper(gpa, &.{ 's', 't', 'r', 'a', 0x00DF, 'e' });
    defer gpa.free(upper);
    try testing.expectEqualSlices(u21, &.{ 'S', 'T', 'R', 'A', 'S', 'S', 'E' }, upper);

    const lower = try unicode.lower(gpa, &.{ 0x0391, 0x03A3 });
    defer gpa.free(lower);
    try testing.expectEqualSlices(u21, &.{ 0x03B1, 0x03C2 }, lower);

    const folded = try unicode.fold(gpa, &.{ 'S', 't', 'r', 'a', 0x00DF, 'e' });
    defer gpa.free(folded);
    try testing.expectEqualSlices(u21, &.{ 's', 't', 'r', 'a', 's', 's', 'e' }, folded);

    try testing.expectEqual(@as(u21, 'i'), unicode.toLower('I'));
    try testing.expectEqual(@as(u21, 'i'), unicode.toLower(0x0130));
    try testing.expectEqual(@as(u21, 0x00DF), unicode.foldSimple(0x00DF));
}

test "normalization" {
    const gpa = testing.allocator;
    const normalize = text.normalize;

    const decomposed = try normalize.normalize(gpa, .nfd, &.{0x00C5});
    defer gpa.free(decomposed);
    try testing.expectEqualSlices(u21, &.{ 'A', 0x030A }, decomposed);

    const composed = try normalize.normalize(gpa, .nfc, decomposed);
    defer gpa.free(composed);
    try testing.expectEqualSlices(u21, &.{0x00C5}, composed);

    try testing.expect(try normalize.isNormalized(gpa, .nfc, &.{0x00C5}));
    try testing.expectEqual(@as(u21, 0x00C5), normalize.composePair('A', 0x030A).?);
    try testing.expectEqual(.{ 'A', 0x030A }, normalize.decomposePair(0x00C5));
    try testing.expectEqual(.{ 0x00C5, null }, normalize.decomposeStep(0x212B));
    try testing.expect(normalize.isCompositionExcluded(0x212B));
    try testing.expectEqual(@as(u8, 230), normalize.combiningClass(0x0301));
}

test "segmentation" {
    const segment = text.segment;

    const mixed = "e\u{0301}x";
    try testing.expect(segment.isGraphemeBoundary(mixed, 0));
    try testing.expect(!segment.isGraphemeBoundary(mixed, 1));
    try testing.expect(segment.isGraphemeBoundary(mixed, 3));

    var clusters = segment.graphemes(mixed);
    try testing.expectEqualStrings("e\u{0301}", clusters.next().?);
    try testing.expectEqualStrings("x", clusters.next().?);
    try testing.expect(clusters.next() == null);

    try testing.expectEqual(@as(usize, 3), segment.graphemeEnd(mixed, 0));
    try testing.expectEqual(@as(usize, 0), segment.graphemeStart(mixed, 3));
    try testing.expectEqual(@as(usize, 2), segment.repairGraphemes("e", "\u{0301}x"));

    try testing.expect(segment.isEmoji("😀"));
    try testing.expect(segment.isEmoji("❤\u{fe0f}"));
    try testing.expect(!segment.isEmoji("❤"));
    try testing.expect(!segment.isEmoji("❤\u{fe0e}"));

    var words = segment.words(&.{ 'h', 'i', ' ', 'y', 'o', 'u' });
    try testing.expectEqualSlices(u21, &.{ 'h', 'i' }, words.next().?);
    try testing.expectEqualSlices(u21, &.{' '}, words.next().?);
    try testing.expectEqualSlices(u21, &.{ 'y', 'o', 'u' }, words.next().?);
    try testing.expect(segment.isWordBoundary(&.{ 'h', 'i' }, 0));

    var sentences = segment.sentences(&.{ 'O', 'n', 'e', '.', ' ', 'T', 'w', 'o', '.' });
    try testing.expectEqualSlices(u21, &.{ 'O', 'n', 'e', '.', ' ' }, sentences.next().?);
    try testing.expectEqualSlices(u21, &.{ 'T', 'w', 'o', '.' }, sentences.next().?);
    try testing.expect(segment.isSentenceBoundary(&.{ 'O', 'n', 'e', '.' }, 0));
}

test "line breaking" {
    const linebreak = text.linebreak;

    const input = "well-known";
    var iterator: linebreak.Iterator(rules) = .init(input);
    try testing.expectEqual(@as(?usize, 5), iterator.next());
    try testing.expectEqual(@as(?usize, input.len), iterator.next());
    try testing.expectEqual(@as(?usize, null), iterator.next());

    // The words come from the weights in the package.
    const thai = "ภาษาไทยไม่มีช่องว่างคำ";
    var words: linebreak.Iterator(.{ .words = true }) = .init(thai);
    var start: usize = 0;
    for ([_][]const u8{ "ภาษา", "ไทย", "ไม่มี", "ช่อง", "ว่าง", "คำ" }) |word| {
        const end = words.next() orelse return error.TooFewWords;
        try testing.expectEqualStrings(word, thai[start..end]);
        start = end;
    }
    try testing.expectEqual(@as(?usize, null), words.next());

    // Without them, the text is one piece.
    var plain: linebreak.Iterator(.{ .words = false }) = .init(thai);
    try testing.expectEqual(@as(?usize, thai.len), plain.next());

    // One place at a time. The first word has no letter before it.
    var starts: usize = 0;
    for (0..thai.len) |index| {
        const place = linebreak.words.Place.at(thai, index) orelse continue;
        starts += @intFromBool(place.startsWord());
    }
    try testing.expectEqual(@as(usize, 5), starts);
}

test "bidirectional text" {
    const bidi = text.bidi;

    const input = [_]u21{ 0x05D0, 0x05D1 };
    var scratch: [input.len]bidi.Scratch = undefined;
    var levels: [input.len]u8 = undefined;
    var order: [input.len]usize = undefined;

    const level = bidi.resolve(&input, .auto, &scratch, &levels);
    try testing.expectEqual(@as(u8, 1), level);
    try testing.expectEqualSlices(u8, &.{ 1, 1 }, &levels);

    bidi.reorder(&input, level, &levels, &order);
    try testing.expectEqualSlices(usize, &.{ 1, 0 }, &order);

    try testing.expect(bidi.isMirrored('('));
    try testing.expectEqual(@as(?u21, ')'), bidi.mirror('('));
    try testing.expectEqual(@as(?u21, null), bidi.mirror('a'));
    try testing.expect(bidi.isRemoved(0x202E));
    try testing.expect(!bidi.isRemoved('a'));
}
