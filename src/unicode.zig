//! Unicode character data in Zig, generated from the Unicode Character
//! Database.
//!
//! `category` answers the general category of one code point. The group
//! predicates (`isLetter`, `isMark`, and the rest) are that answer checked
//! against a set. `isIdStart` and `isIdContinue` are UAX #31 identifiers, and
//! the `xid` forms are the NFKC-closed versions. `isWhiteSpace` is the
//! White_Space property. The `toUpper`, `toLower`, and `toTitle` functions are
//! the simple one-to-one mappings.
//!
//! Every table comes from the Unicode Character Database at the release
//! `version` names. `just regen` rebuilds `tables.zig` from the UCD release
//! pinned in `build.zig.zon`; nothing in the table is edited by hand.

const std = @import("std");
const Allocator = std.mem.Allocator;

const table = @import("table.zig");
const tables = @import("tables.zig");

/// A Unicode block, from `Blocks.txt`.
pub const Block = tables.Block;
/// A Unicode general category, `Lu` through `Cn`.
pub const Category = tables.Category;
/// How a letter joins its neighbors, `U` when it does not.
pub const JoiningType = tables.JoiningType;
/// A Unicode script, from `Scripts.txt`.
pub const Script = tables.Script;
/// The Unicode release the tables come from, such as `"18.0.0"`.
pub const version = tables.version;
/// How a character stands in vertical text, from UAX #50. Kanji, most kana, and
/// Hangul are `upright`, and Latin letters, digits, and Arabic are `rotated` by
/// 90 degrees clockwise. The others take the vertical form of the font. One
/// without a form stands upright when it is `transformed_upright`, such as `、`
/// and `っ`, and is rotated when it is `transformed_rotated`, such as `「` and `ー`.
pub const VerticalOrientation = tables.VerticalOrientation;

/// The highest code point, U+10FFFF.
pub const max_code_point: u21 = 0x10FFFF;

/// The general category of `cp`. A code point with no explicit entry in
/// `UnicodeData.txt` is `.Cn`.
pub fn category(cp: u21) Category {
    return @fromBackingInt(tables.category.get(cp));
}

/// Lu, Ll, Lt, Lm, and Lo.
pub fn isLetter(cp: u21) bool {
    return switch (category(cp)) {
        .Lu, .Ll, .Lt, .Lm, .Lo => true,
        else => false,
    };
}

/// Mn, Mc, and Me.
pub fn isMark(cp: u21) bool {
    return switch (category(cp)) {
        .Mn, .Mc, .Me => true,
        else => false,
    };
}

/// Nd, Nl, and No.
pub fn isNumber(cp: u21) bool {
    return switch (category(cp)) {
        .Nd, .Nl, .No => true,
        else => false,
    };
}

/// Pc, Pd, Ps, Pe, Pi, Pf, and Po.
pub fn isPunctuation(cp: u21) bool {
    return switch (category(cp)) {
        .Pc, .Pd, .Ps, .Pe, .Pi, .Pf, .Po => true,
        else => false,
    };
}

/// Sm, Sc, Sk, and So.
pub fn isSymbol(cp: u21) bool {
    return switch (category(cp)) {
        .Sm, .Sc, .Sk, .So => true,
        else => false,
    };
}

/// Zs, Zl, and Zp.
pub fn isSeparator(cp: u21) bool {
    return switch (category(cp)) {
        .Zs, .Zl, .Zp => true,
        else => false,
    };
}

/// Cc, Cf, Cs, Co, and Cn.
pub fn isOther(cp: u21) bool {
    return switch (category(cp)) {
        .Cc, .Cf, .Cs, .Co, .Cn => true,
        else => false,
    };
}

/// Cc.
pub fn isControl(cp: u21) bool {
    return category(cp) == .Cc;
}

/// Cs.
pub fn isSurrogate(cp: u21) bool {
    return category(cp) == .Cs;
}

/// Co.
pub fn isPrivateUse(cp: u21) bool {
    return category(cp) == .Co;
}

/// Cn.
pub fn isUnassigned(cp: u21) bool {
    return category(cp) == .Cn;
}

/// True for every code point with an assigned category, which is everything
/// except `.Cn`.
pub fn isAssigned(cp: u21) bool {
    return category(cp) != .Cn;
}

/// The script of `cp`, from the Script property. Unassigned code points are
/// `.Unknown`.
pub fn script(cp: u21) Script {
    return @fromBackingInt(tables.script.get(cp));
}

/// The ISO 15924 code of a script, such as `"Latn"`. Unknown is `"Zzzz"`.
pub fn scriptCode(script_value: Script) [4]u8 {
    return tables.script_codes[@backingInt(script_value)];
}

/// The Joining_Type property, which decides the forms of Arabic letters and of
/// others that connect.
pub fn joiningType(cp: u21) JoiningType {
    return @fromBackingInt(tables.joining_type.get(cp));
}

/// The Vertical_Orientation property. Unassigned and private-use code points in
/// ranges meant for East Asian text are `.upright`.
pub fn verticalOrientation(cp: u21) VerticalOrientation {
    return @fromBackingInt(tables.vertical_orientation.get(cp));
}

/// The block of `cp`, from the Block property. Code points between blocks are
/// `.No_Block`.
pub fn block(cp: u21) Block {
    return @fromBackingInt(tables.block.get(cp / 16));
}

/// A block and the code points it covers, both ends included.
pub const BlockRange = struct {
    start: u21,
    end: u21,
    block: Block,
};

/// The range `block_value` covers, or null for `.No_Block`, which is not one
/// range.
pub fn blockRange(block_value: Block) ?BlockRange {
    if (block_value == .No_Block) return null;
    const start, const end = tables.block_ranges[@backingInt(block_value)];
    return .{ .start = start, .end = end, .block = block_value };
}

/// The Cased property, which the Final_Sigma rule uses. Some cased characters,
/// such as `ª`, have no case mapping.
pub fn isCased(cp: u21) bool {
    return tables.cased.contains(cp);
}

/// The Case_Ignorable property: case mapping skips these when it looks for a
/// neighboring cased letter.
pub fn isCaseIgnorable(cp: u21) bool {
    return tables.case_ignorable.contains(cp);
}

/// The White_Space property from `PropList.txt`. It covers ASCII space and
/// tab, the line breaks, the no-break spaces, and the Unicode spaces, and it
/// excludes U+200B.
pub fn isWhiteSpace(cp: u21) bool {
    return tables.white_space.contains(cp);
}

/// UAX #31 `ID_Start`. A language that allows `_` or `$` in a name adds that
/// rule itself, because UAX #31 does not.
pub fn isIdStart(cp: u21) bool {
    return tables.id_start.contains(cp);
}

/// UAX #31 `ID_Continue`.
pub fn isIdContinue(cp: u21) bool {
    return tables.id_continue.contains(cp);
}

/// UAX #31 `XID_Start`, the NFKC-closed form.
pub fn isXidStart(cp: u21) bool {
    return tables.xid_start.contains(cp);
}

/// UAX #31 `XID_Continue`, the NFKC-closed form.
pub fn isXidContinue(cp: u21) bool {
    return tables.xid_continue.contains(cp);
}

/// The simple uppercase mapping from `UnicodeData.txt`, or `cp` when there is
/// none. `toUpperFull` is the mapping that can expand.
pub fn toUpper(cp: u21) u21 {
    return mapSimple(tables.upper, cp);
}

/// The simple lowercase mapping, or `cp` when there is none.
pub fn toLower(cp: u21) u21 {
    return mapSimple(tables.lower, cp);
}

/// The simple titlecase mapping, or `cp` when there is none.
pub fn toTitle(cp: u21) u21 {
    return mapSimple(tables.title, cp);
}

/// The full uppercase mapping, which can expand to three code points. The
/// result points into `buf`.
pub fn toUpperFull(cp: u21, buf: *[3]u21) []const u21 {
    return mapFull(&tables.full_upper, tables.upper, cp, buf);
}

/// The full lowercase mapping, which can expand to three code points. The
/// result points into `buf`. The Final_Sigma rule depends on context; `lower`
/// applies it.
pub fn toLowerFull(cp: u21, buf: *[3]u21) []const u21 {
    return mapFull(&tables.full_lower, tables.lower, cp, buf);
}

/// The full titlecase mapping, which can expand to three code points. The
/// result points into `buf`.
pub fn toTitleFull(cp: u21, buf: *[3]u21) []const u21 {
    return mapFull(&tables.full_title, tables.title, cp, buf);
}

/// The full uppercase mapping of a string. The caller frees the result.
pub fn upper(allocator: Allocator, input: []const u21) ![]u21 {
    return mapString(toUpperFull, allocator, input);
}

/// The full lowercase mapping of a string, including the Final_Sigma rule.
/// The caller frees the result.
pub fn lower(allocator: Allocator, input: []const u21) ![]u21 {
    var out: std.ArrayList(u21) = try .initCapacity(allocator, input.len);
    errdefer out.deinit(allocator);
    for (input, 0..) |cp, index| {
        var buf: [3]u21 = undefined;
        const final = cp == 0x03A3 and isFinalSigma(input, index);
        const mapped: []const u21 = if (final) &.{0x03C2} else toLowerFull(cp, &buf);
        try out.appendSlice(allocator, mapped);
    }
    return out.toOwnedSlice(allocator);
}

/// The full titlecase mapping applied to each code point. Word-aware title
/// casing belongs to the caller; this does not segment words.
pub fn title(allocator: Allocator, input: []const u21) ![]u21 {
    return mapString(toTitleFull, allocator, input);
}

/// The full case folding of one code point, which can expand to three. The
/// result points into `buf`.
pub fn foldFull(cp: u21, buf: *[3]u21) []const u21 {
    // ASCII folds without a table: only A-Z change and none expand.
    if (cp < 0x80) {
        buf[0] = if (cp -% 'A' < 26) cp + ('a' - 'A') else cp;
        return buf[0..1];
    }
    return mapFull(&tables.full_fold, tables.fold, cp, buf);
}

/// The simple case folding of one code point, or `cp` when there is none.
/// Simple folding does not expand; `ß > ss` needs `foldFull`.
pub fn foldSimple(cp: u21) u21 {
    return mapSimple(tables.fold, cp);
}

/// The full case folding of a string. The caller frees the result.
pub fn fold(allocator: Allocator, input: []const u21) ![]u21 {
    return mapString(foldFull, allocator, input);
}

fn mapSimple(deltas: anytype, cp: u21) u21 {
    return @intCast(@as(i32, cp) + tables.case_deltas[deltas.get(cp)]);
}

fn mapFull(full: []const [4]u21, deltas: anytype, cp: u21, buf: *[3]u21) []const u21 {
    // The rows start after ASCII, so most text needs no search.
    if (cp >= full[0][0]) if (table.find(4, full, cp)) |row| {
        buf.* = row[1..].*;
        return buf[0 .. std.mem.findScalar(u21, buf, 0) orelse buf.len];
    };
    buf[0] = mapSimple(deltas, cp);
    return buf[0..1];
}

fn mapString(
    comptime map: fn (u21, *[3]u21) []const u21,
    allocator: Allocator,
    input: []const u21,
) ![]u21 {
    var out: std.ArrayList(u21) = try .initCapacity(allocator, input.len);
    errdefer out.deinit(allocator);
    for (input) |cp| {
        var buf: [3]u21 = undefined;
        try out.appendSlice(allocator, map(cp, &buf));
    }
    return out.toOwnedSlice(allocator);
}

fn isFinalSigma(input: []const u21, index: usize) bool {
    var before = index;
    var preceded = false;
    while (before > 0) {
        before -= 1;
        const cp = input[before];
        if (isCaseIgnorable(cp)) continue;
        preceded = isCased(cp);
        break;
    }
    if (!preceded) return false;

    var after = index + 1;
    while (after < input.len) : (after += 1) {
        const cp = input[after];
        if (isCaseIgnorable(cp)) continue;
        return !isCased(cp);
    }
    return true;
}

const testing = std.testing;

test "the table names the release" {
    try testing.expectEqualStrings("18.0.0", version);
}

test "categories" {
    try testing.expectEqual(Category.Lu, category('A'));
    try testing.expectEqual(Category.Ll, category('a'));
    try testing.expectEqual(Category.Nd, category('0'));
    try testing.expectEqual(Category.Zs, category(' '));
    try testing.expectEqual(Category.Mn, category(0x0300));
    try testing.expectEqual(Category.So, category(0x2603));
    try testing.expectEqual(Category.Cs, category(0xD800));
    try testing.expectEqual(Category.Co, category(0xE000));
    try testing.expectEqual(Category.Cn, category(0x10FFFF));
}

test "the group predicates agree with the category" {
    // The first letter of a category names its group. These code points have
    // every category.
    var seen: std.EnumSet(Category) = .empty;
    for (0..0xE001) |index| {
        const cp: u21 = @intCast(index);
        const value = category(cp);
        if (seen.contains(value)) continue;
        seen.insert(value);

        const group = @tagName(value)[0];
        try testing.expectEqual(group == 'L', isLetter(cp));
        try testing.expectEqual(group == 'M', isMark(cp));
        try testing.expectEqual(group == 'N', isNumber(cp));
        try testing.expectEqual(group == 'P', isPunctuation(cp));
        try testing.expectEqual(group == 'S', isSymbol(cp));
        try testing.expectEqual(group == 'Z', isSeparator(cp));
        try testing.expectEqual(group == 'C', isOther(cp));
        try testing.expectEqual(value == .Cc, isControl(cp));
        try testing.expectEqual(value == .Cs, isSurrogate(cp));
        try testing.expectEqual(value == .Co, isPrivateUse(cp));
        try testing.expectEqual(value == .Cn, isUnassigned(cp));
        try testing.expectEqual(value != .Cn, isAssigned(cp));
    }
    try testing.expectEqual(std.enums.values(Category).len, seen.count());
}

test "white space" {
    try testing.expect(isWhiteSpace(' '));
    try testing.expect(isWhiteSpace('\t'));
    try testing.expect(isWhiteSpace(0x00A0));
    try testing.expect(isWhiteSpace(0x2028));
    try testing.expect(!isWhiteSpace(0x200B));
    try testing.expect(!isWhiteSpace('a'));
}

test "identifiers" {
    try testing.expect(isIdStart('A'));
    try testing.expect(isIdStart(0x00AA));
    try testing.expect(!isIdStart('_'));
    try testing.expect(!isIdStart('$'));
    try testing.expect(!isIdStart('0'));
    try testing.expect(isIdContinue('_'));
    try testing.expect(isIdContinue('0'));
    try testing.expect(isIdContinue(0x0300));
    try testing.expect(isIdContinue(0x200C));
    try testing.expect(isIdContinue(0x00B7));
    try testing.expect(!isIdContinue('-'));
}

test "the NFKC-closed identifiers differ where NFKC maps the character" {
    // U+037A is ID_Start and ID_Continue, and not XID_Start or XID_Continue:
    // NFKC turns it into a space followed by a combining mark.
    try testing.expect(isIdStart(0x037A));
    try testing.expect(!isXidStart(0x037A));
    try testing.expect(isIdContinue(0x037A));
    try testing.expect(!isXidContinue(0x037A));
}

test "simple case mappings" {
    try testing.expectEqual(@as(u21, 'A'), toUpper('a'));
    try testing.expectEqual(@as(u21, 'a'), toLower('A'));
    try testing.expectEqual(@as(u21, 0x01C5), toTitle(0x01C4));
    // A simple mapping leaves a character alone when the full mapping is
    // more than one code point.
    try testing.expectEqual(@as(u21, 0x00DF), toUpper(0x00DF));
    try testing.expectEqual(@as(u21, 'i'), toLower(0x0130));
    try testing.expectEqual(@as(u21, 0x10FFFF), toUpper(0x10FFFF));
}

test "scripts" {
    try testing.expectEqual(Script.Latin, script('A'));
    try testing.expectEqual(Script.Greek, script(0x03B1));
    try testing.expectEqual(Script.Han, script(0x4E00));
    try testing.expectEqual(Script.Common, script('0'));
    try testing.expectEqual(Script.Inherited, script(0x0300));
    try testing.expectEqual(Script.Unknown, script(0x10FFFF));

    try testing.expectEqualStrings("Latn", &scriptCode(.Latin));
    try testing.expectEqualStrings("Zinh", &scriptCode(.Inherited));
    try testing.expectEqualStrings("Zzzz", &scriptCode(.Unknown));
}

test "joining types" {
    try testing.expectEqual(JoiningType.D, joiningType(0x0628));
    try testing.expectEqual(JoiningType.R, joiningType(0x0627));
    try testing.expectEqual(JoiningType.T, joiningType(0x064E));
    try testing.expectEqual(JoiningType.C, joiningType(0x200D));
    try testing.expectEqual(JoiningType.U, joiningType('A'));
}

test "vertical orientation" {
    for ([_]struct { VerticalOrientation, []const u21 }{
        .{ .rotated, &.{ 'A', '0', 0x0628, 0x2026, 0xFF71, 0x10FFFF } },
        .{ .upright, &.{ 0x6F22, 0x3042, 0xD55C, 0x00A9, 0xFF21, 0xE000, 0x2A6E0 } },
        .{ .transformed_upright, &.{ 0x3001, 0x3063, 0x30E7, 0xFF01 } },
        .{ .transformed_rotated, &.{ 0x300C, 0x30FC, 0xFF08, 0x301C } },
    }) |case| {
        for (case[1]) |cp| try testing.expectEqual(case[0], verticalOrientation(cp));
    }
}

test "blocks" {
    try testing.expectEqual(Block.Basic_Latin, block('A'));
    try testing.expectEqual(Block.Combining_Diacritical_Marks, block(0x0300));
    try testing.expectEqual(Block.CJK_Unified_Ideographs, block(0x4E00));
    try testing.expectEqual(Block.No_Block, block(0x2FE0));
    try testing.expectEqual(Block.Supplementary_Private_Use_Area_B, block(0x10FFFF));

    const latin = blockRange(.Basic_Latin) orelse return error.NoBlock;
    try testing.expectEqual(@as(u21, 0x0000), latin.start);
    try testing.expectEqual(@as(u21, 0x007F), latin.end);
}

test "full case mappings" {
    var buf: [3]u21 = undefined;
    try testing.expectEqualSlices(u21, &.{ 'S', 'S' }, toUpperFull(0x00DF, &buf));
    try testing.expectEqualSlices(u21, &.{'A'}, toUpperFull('a', &buf));
    try testing.expectEqualSlices(u21, &.{ 0x0069, 0x0307 }, toLowerFull(0x0130, &buf));
    try testing.expectEqualSlices(u21, &.{0x01C5}, toTitleFull(0x01C6, &buf));
}

test "string casing and the final sigma" {
    const allocator = testing.allocator;

    const upper_str = try upper(allocator, &.{ 's', 't', 'r', 'a', 0x00DF, 'e' });
    defer allocator.free(upper_str);
    try testing.expectEqualSlices(u21, &.{ 'S', 'T', 'R', 'A', 'S', 'S', 'E' }, upper_str);

    const final = try lower(allocator, &.{ 0x0391, 0x03A3 });
    defer allocator.free(final);
    try testing.expectEqualSlices(u21, &.{ 0x03B1, 0x03C2 }, final);

    // A lone sigma has no preceding cased letter, so it is not final.
    const lone = try lower(allocator, &.{0x03A3});
    defer allocator.free(lone);
    try testing.expectEqualSlices(u21, &.{0x03C3}, lone);

    // A following cased letter also keeps the ordinary sigma.
    const medial = try lower(allocator, &.{ 0x0391, 0x03A3, 0x0391 });
    defer allocator.free(medial);
    try testing.expectEqualSlices(u21, &.{ 0x03B1, 0x03C3, 0x03B1 }, medial);

    const titled = try title(allocator, &.{ 0x01C6, 'a' });
    defer allocator.free(titled);
    try testing.expectEqualSlices(u21, &.{ 0x01C5, 'A' }, titled);
}

test "case folding" {
    var buf: [3]u21 = undefined;
    try testing.expectEqualSlices(u21, &.{ 's', 's' }, foldFull(0x00DF, &buf));
    try testing.expectEqualSlices(u21, &.{ 's', 's' }, foldFull(0x1E9E, &buf));
    try testing.expectEqualSlices(u21, &.{'a'}, foldFull('A', &buf));
    try testing.expectEqual(@as(u21, 0x00DF), foldSimple(0x00DF));
    try testing.expectEqual(@as(u21, 'a'), foldSimple('A'));

    const allocator = testing.allocator;
    const folded = try fold(allocator, &.{ 'S', 't', 'r', 'a', 0x00DF, 'e' });
    defer allocator.free(folded);
    try testing.expectEqualSlices(u21, &.{ 's', 't', 'r', 'a', 's', 's', 'e' }, folded);
}

test "ASCII case folding stays in ASCII" {
    var buf: [3]u21 = undefined;
    for (0..0x80) |index| {
        const cp: u21 = @intCast(index);
        const expected: u21 = if (cp >= 'A' and cp <= 'Z') cp + ('a' - 'A') else cp;
        try testing.expectEqualSlices(u21, &.{expected}, foldFull(cp, &buf));
    }
    // The first expansion is U+00DF, above the fast path.
    try testing.expectEqualSlices(u21, &.{ 's', 's' }, foldFull(0x00DF, &buf));
    try testing.expectEqualSlices(u21, &.{0x03BC}, foldFull(0x00B5, &buf));
}
