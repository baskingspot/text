//! Properties of normalization and case mapping on generated text, which need
//! no Unicode data, and allocation failures. `test/ucd.zig` checks the results
//! themselves.

const std = @import("std");
const Allocator = std.mem.Allocator;
const testing = std.testing;

const text = @import("text");
const bidi = text.bidi;
const normalize = text.normalize;
const unicode = text.unicode;

const generate = @import("generate.zig");

const forms = std.enums.values(normalize.Form);

/// Characters that decompose, compose, reorder, or block each other.
const related = [_]u21{
    // Bases with chained composites: a, s, o, alpha, omega.
    'a',    's',    'o',    0x03B1, 0x03C9,
    // Marks of the classes 0, 1, 202, 216, 220, 230, and 240.
    0x034F, 0x0338, 0x0327, 0x031B, 0x0323,
    0x0302, 0x0301, 0x0307, 0x0308, 0x0313,
    0x0345,
    // Composites of two and three levels.
    0x00E2, 0x1EAD, 0x1E69, 0x1EE3,
    0x1F84,
    // Singletons: angstrom, ohm, and one that maps to a composite.
    0x212B, 0x2126, 0x1F71,
    // Composition exclusions: by script, and two non-starter decompositions.
    0x0958,
    0x0344, 0x0F73,
    // Two starters that compose, and their composite.
    0x09C7, 0x09BE, 0x09CB,
    // Compatibility mappings to one, two, and three code points, and one to a
    // composite of its own.
    0x017F, 0xFB01, 0x33A5, 0x1E9B,
};

const hangul = [_]u21{
    0x1100, 0x1112, 0x1113, 0x1161, 0x1175, 0x1176, 0x11A7, 0x11A8, 0x11C2, 0x11C3,
    0xAC00, 0xAC01, 0xD788, 0xD7A3, 0xD7A4, 0x3131, 0x0301,
};

test "a second normalization changes only what its form asks for" {
    try generate.random(normalizesOnce, &related, 8, 2000);
    try generate.random(normalizesOnce, &hangul, 6, 1000);
}

/// The identities of UAX #15, such as NFC(NFD(x)) = NFC(x) and NFC(NFKD(x)) =
/// NFKC(x). A form after itself is idempotence.
fn normalizesOnce(allocator: Allocator, input: []const u21) !bool {
    var normalized: std.enums.EnumArray(normalize.Form, []const u21) = .initUndefined();
    for (forms) |form| {
        normalized.set(form, try normalize.normalize(allocator, form, input));
        const unchanged = std.mem.eql(u21, normalized.get(form), input);
        if (unchanged != try normalize.isNormalized(allocator, form, input)) return false;
    }
    for (forms) |inner| {
        for (forms) |outer| {
            // Compatibility mappings do not come back, and composition is
            // undone unless the outer form does it too.
            const compatible = inner == .nfkd or inner == .nfkc or
                outer == .nfkd or outer == .nfkc;
            const expected: normalize.Form = switch (outer) {
                .nfd, .nfkd => if (compatible) .nfkd else .nfd,
                .nfc, .nfkc => if (compatible) .nfkc else .nfc,
            };
            const twice = try normalize.normalize(allocator, outer, normalized.get(inner));
            if (!std.mem.eql(u21, normalized.get(expected), twice)) return false;
        }
    }
    return true;
}

/// Sigma, and a character of each kind Final_Sigma tells apart.
const sigma_contexts = [_]u21{
    0x03A3,
    'a', // cased
    0x00AD, // case-ignorable
    0x0345, // both
    ' ', // neither
};

test "a string maps like its code points, except for a final sigma" {
    // One mapping of each length, a titlecase letter, and U+0130, whose
    // lowercase expands.
    const casing = sigma_contexts ++ [_]u21{ 0x00DF, 0x0130, 0x01C4, 0x01C5, 0xFB03, 0x1E9E, 'Z' };
    try generate.exhaustive(mapsEachCodePoint, &sigma_contexts, 5);
    try generate.random(mapsEachCodePoint, &casing, 12, 1000);
}

fn mapsEachCodePoint(allocator: Allocator, input: []const u21) !bool {
    var upper: std.ArrayList(u21) = .empty;
    var lower: std.ArrayList(u21) = .empty;
    var title: std.ArrayList(u21) = .empty;
    var fold: std.ArrayList(u21) = .empty;
    for (input, 0..) |cp, index| {
        var buffer: [3]u21 = undefined;
        try upper.appendSlice(allocator, unicode.toUpperFull(cp, &buffer));
        try title.appendSlice(allocator, unicode.toTitleFull(cp, &buffer));
        try fold.appendSlice(allocator, unicode.foldFull(cp, &buffer));
        if (cp == 0x03A3 and isFinalSigma(input[0..index], input[index + 1 ..])) {
            try lower.append(allocator, 0x03C2);
        } else {
            try lower.appendSlice(allocator, unicode.toLowerFull(cp, &buffer));
        }
    }
    return std.mem.eql(u21, upper.items, try unicode.upper(allocator, input)) and
        std.mem.eql(u21, lower.items, try unicode.lower(allocator, input)) and
        std.mem.eql(u21, title.items, try unicode.title(allocator, input)) and
        std.mem.eql(u21, fold.items, try unicode.fold(allocator, input));
}

/// Final_Sigma in table 3-17 of the core specification:
///
///     before C:  \p{cased} (\p{Case_Ignorable})*
///     after C: ! ( (\p{Case_Ignorable})* \p{cased} )
///
/// The operator `*` is possessive there: a character that is both cased and
/// case-ignorable, such as U+0345, always belongs to it.
fn isFinalSigma(before: []const u21, after: []const u21) bool {
    var follows_cased = false;
    for (before) |cp| {
        if (!unicode.isCaseIgnorable(cp)) follows_cased = unicode.isCased(cp);
    }
    var precedes_cased = false;
    var index = after.len;
    while (index > 0) : (index -= 1) {
        const cp = after[index - 1];
        if (!unicode.isCaseIgnorable(cp)) precedes_cased = unicode.isCased(cp);
    }
    return follows_cased and !precedes_cased;
}

test "normalize and isNormalized free everything when an allocation fails" {
    for (forms) |form| try expectNoLeak(normalizeOnly, .{form});
}

fn normalizeOnly(allocator: Allocator, form: normalize.Form) !void {
    _ = try normalize.isNormalized(allocator, form, long);
    allocator.free(try normalize.normalize(allocator, form, long));
}

test "upper frees everything when an allocation fails" {
    try expectNoLeak(mapOnly, .{unicode.upper});
}

test "lower frees everything when an allocation fails" {
    try expectNoLeak(mapOnly, .{unicode.lower});
}

test "title frees everything when an allocation fails" {
    try expectNoLeak(mapOnly, .{unicode.title});
}

test "fold frees everything when an allocation fails" {
    try expectNoLeak(mapOnly, .{unicode.fold});
}

fn mapOnly(allocator: Allocator, map: *const fn (Allocator, []const u21) anyerror![]u21) !void {
    allocator.free(try map(allocator, long));
}

test "bidi.resolve frees everything when an allocation fails" {
    for (std.enums.values(bidi.Direction)) |direction| {
        try expectNoLeak(resolveOnly, .{direction});
    }
}

fn resolveOnly(allocator: Allocator, direction: bidi.Direction) !void {
    // Matched and unmatched isolates, brackets, an override, and a number.
    const input: [10][14]u21 = @splat(.{
        'a', '(', 0x2067, 0x05D0, '[', 'b', ']', 0x2069, ')', 0x202E, '1', 0x202C, 0x2066, 0x0627,
    });
    const resolved = try bidi.resolve(allocator, @ptrCast(&input), direction);
    resolved.deinit(allocator);
}

/// Long enough that the output grows several times.
const long: []const u21 = @ptrCast(&@as([40][4]u21, @splat(.{ 'a', 0x03A3, 0x1EAD, 0xFB03 })));

fn expectNoLeak(comptime run: anytype, args: anytype) !void {
    try testing.checkAllAllocationFailures(testing.allocator, run, args);
}
