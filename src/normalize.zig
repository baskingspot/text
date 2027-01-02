//! Unicode normalization forms.
//!
//! `normalize` implements the four forms from UAX #15: NFC, NFD, NFKC, and
//! NFKD. It works on code points, so a UTF-8 caller decodes and re-encodes.
//! The data comes from `UnicodeData.txt`, `DerivedNormalizationProps.txt`, and
//! the Hangul syllable algorithm.

const std = @import("std");
const Allocator = std.mem.Allocator;

const table = @import("table.zig");
const tables = @import("tables.zig");

/// The first code point with a nonzero canonical combining class.
const first_combining_mark: u21 = 0x0300;
/// The first code point with a decomposition, canonical or compatible.
const first_decomposition: u21 = 0x00A0;

/// One of the four normalization forms.
pub const Form = enum {
    /// Canonical decomposition.
    nfd,
    /// Canonical decomposition followed by canonical composition.
    nfc,
    /// Compatibility decomposition.
    nfkd,
    /// Compatibility decomposition followed by canonical composition.
    nfkc,
};

/// Normalize `input` into `form`. The caller frees the result.
pub fn normalize(
    allocator: Allocator,
    form: Form,
    input: []const u21,
) ![]u21 {
    var out: std.ArrayList(u21) = try .initCapacity(allocator, input.len);
    errdefer out.deinit(allocator);

    const compatibility = form == .nfkc or form == .nfkd;
    for (input) |cp| {
        try decomposeInto(allocator, &out, cp, compatibility);
    }
    canonicalOrder(out.items);

    if (form == .nfc or form == .nfkc) {
        out.shrinkRetainingCapacity(compose(out.items));
    }
    return out.toOwnedSlice(allocator);
}

/// True when `input` is already in `form`. The check normalizes and compares,
/// so it allocates.
pub fn isNormalized(
    allocator: Allocator,
    form: Form,
    input: []const u21,
) !bool {
    const normalized = try normalize(allocator, form, input);
    defer allocator.free(normalized);
    return std.mem.eql(u21, normalized, input);
}

/// The canonical combining class of `cp`. Code points with no entry are 0.
pub fn combiningClass(cp: u21) u8 {
    // No code point below the first combining mark has a nonzero class.
    if (cp < first_combining_mark) return 0;
    return tables.combining_class.get(cp);
}

/// The Full_Composition_Exclusion property: NFC never keeps this code point. It
/// is a duplicate, such as the ohm sign, or stays in parts.
pub fn isCompositionExcluded(cp: u21) bool {
    return tables.composition_excluded.contains(cp);
}

/// The composite that NFC makes of a code point and the one after it, or null.
/// Whether a mark between them blocks this is up to the caller.
pub fn composePair(first: u21, second: u21) ?u21 {
    // Nothing below the first combining mark composes with what is before it.
    if (second < first_combining_mark) return null;

    if (first >= hangul.l_base and first < hangul.l_base + hangul.l_count and
        second >= hangul.v_base and second < hangul.v_base + hangul.v_count)
    {
        const l_index = first - hangul.l_base;
        const v_index = second - hangul.v_base;
        return hangul.s_base + (l_index * hangul.v_count + v_index) * hangul.t_count;
    }

    if (first >= hangul.s_base and first < hangul.s_base + hangul.s_count and
        (first - hangul.s_base) % hangul.t_count == 0 and
        second > hangul.t_base and second < hangul.t_base + hangul.t_count)
    {
        return first + (second - hangul.t_base);
    }

    const index = tables.composition.get(second);
    if (index == 0) return null;
    const count, _ = tables.compositions[index];
    const rows = tables.compositions[index + 1 ..][0..count];
    const row = table.find(2, rows, first) orelse return null;
    return row[1];
}

/// The pair that `composePair` makes `cp` from, or null. The first of them can
/// be a composite too. A decomposition that NFC does not reverse is not a pair.
pub fn decomposePair(cp: u21) ?[2]u21 {
    if (cp >= hangul.s_base and cp < hangul.s_base + hangul.s_count) {
        const index = cp - hangul.s_base;
        const trailing = index % hangul.t_count;
        if (trailing != 0) return .{ cp - trailing, hangul.t_base + trailing };
        return .{
            hangul.l_base + index / hangul.n_count,
            hangul.v_base + index % hangul.n_count / hangul.t_count,
        };
    }

    const found = std.sort.binarySearch([2]u16, &tables.composites, cp, struct {
        fn order(wanted: u21, entry: [2]u16) std.math.Order {
            return std.math.order(wanted, tables.compositions[entry[0]][1]);
        }
    }.order) orelse return null;
    const row, const header = tables.composites[found];
    return .{ tables.compositions[row][0], tables.compositions[header][1] };
}

/// One step of the canonical decomposition of `cp`, or null if it has none. The
/// second code point is null if `cp` is a duplicate, such as the ohm sign. This
/// includes what NFC does not reverse, which `decomposePair` leaves out.
pub fn decomposeStep(cp: u21) ?struct { u21, ?u21 } {
    if (decomposePair(cp)) |pair| return .{ pair[0], pair[1] };
    if (table.find(2, &tables.duplicates, cp)) |row| return .{ row[1], null };
    const row = table.find(3, &tables.excluded_pairs, cp) orelse return null;
    return .{ row[1], row[2] };
}

const hangul = struct {
    const s_base: u21 = 0xAC00;
    const l_base: u21 = 0x1100;
    const v_base: u21 = 0x1161;
    const t_base: u21 = 0x11A7;
    const l_count: u21 = 19;
    const v_count: u21 = 21;
    const t_count: u21 = 28;
    const n_count: u21 = v_count * t_count;
    const s_count: u21 = l_count * n_count;
};

fn decomposeInto(
    allocator: Allocator,
    out: *std.ArrayList(u21),
    cp: u21,
    compatibility: bool,
) !void {
    // No code point below U+00A0 has a decomposition.
    if (cp < first_decomposition) return out.append(allocator, cp);

    if (cp >= hangul.s_base and cp < hangul.s_base + hangul.s_count) {
        const index = cp - hangul.s_base;
        try out.append(allocator, hangul.l_base + index / hangul.n_count);
        try out.append(allocator, hangul.v_base + (index % hangul.n_count) / hangul.t_count);
        const trailing = index % hangul.t_count;
        if (trailing != 0) {
            try out.append(allocator, hangul.t_base + trailing);
        }
        return;
    }

    const index = tables.decomposition.get(cp);
    const header = tables.decompositions[index];
    const is_compatibility = header & 1 != 0;
    if (index == 0 or (is_compatibility and !compatibility)) {
        return out.append(allocator, cp);
    }
    for (tables.decompositions[index + 1 ..][0 .. header >> 1]) |part| {
        try decomposeInto(allocator, out, part, compatibility);
    }
}

/// Sort each run of marks by combining class. The sort is stable, and a starter
/// (class 0) never moves.
fn canonicalOrder(items: []u21) void {
    var index: usize = 0;
    while (index < items.len) : (index += 1) {
        if (combiningClass(items[index]) == 0) continue;
        const start = index;
        while (index < items.len and combiningClass(items[index]) != 0) index += 1;
        std.mem.sort(u21, items[start..index], {}, lessCombiningClass);
    }
}

fn lessCombiningClass(_: void, a: u21, b: u21) bool {
    return combiningClass(a) < combiningClass(b);
}

/// Compose `items` in place and return the new length. Hangul syllables are
/// composed algorithmically; the rest are in the composition table.
fn compose(items: []u21) usize {
    if (items.len == 0) return 0;

    var starter_index: usize = 0;
    var starter = items[0];
    var last_ccc: u8 = 0;
    var write: usize = 1;

    var read: usize = 1;
    while (read < items.len) : (read += 1) {
        const cp = items[read];
        const ccc = combiningClass(cp);

        if (last_ccc == 0 or last_ccc < ccc) {
            if (composePair(starter, cp)) |composed| {
                items[starter_index] = composed;
                starter = composed;
                continue;
            }
        }

        items[write] = cp;
        write += 1;
        if (ccc == 0) {
            starter_index = write - 1;
            starter = cp;
            last_ccc = 0;
        } else {
            last_ccc = ccc;
        }
    }
    return write;
}

const testing = std.testing;

test "pairs" {
    try testing.expectEqual(0x00C5, composePair('A', 0x030A));
    try testing.expectEqual(.{ 'A', 0x030A }, decomposePair(0x00C5));
    // Only the outer mark comes off.
    try testing.expectEqual(.{ 0x00C5, 0x0301 }, decomposePair(0x01FA));
    try testing.expectEqual(.{ 0x1100, 0x1161 }, decomposePair(0xAC00));
    try testing.expectEqual(.{ 0xAC00, 0x11A8 }, decomposePair(0xAC01));
    // A singleton and a composition exclusion.
    try testing.expectEqual(null, decomposePair(0x212B));
    try testing.expectEqual(null, decomposePair(0x0958));
    try testing.expectEqual(null, composePair(0x0915, 0x093C));
    try testing.expectEqual(null, decomposePair('A'));
    try testing.expectEqual(.{ 0x00C5, null }, decomposeStep(0x212B));
    try testing.expectEqual(.{ 0x0915, 0x093C }, decomposeStep(0x0958));
    try testing.expectEqual(.{ 0x00C5, 0x0301 }, decomposeStep(0x01FA));
    // A ligature is only compatible with its letters.
    try testing.expectEqual(null, decomposeStep(0xFB01));
    try testing.expect(isCompositionExcluded(0x212B));
    try testing.expect(isCompositionExcluded(0x0958));
    try testing.expect(!isCompositionExcluded(0x00C5));
}

test "canonical decomposition and composition" {
    const allocator = testing.allocator;

    const decomposed = try normalize(allocator, .nfd, &.{0x00C5});
    defer allocator.free(decomposed);
    try testing.expectEqualSlices(u21, &.{ 'A', 0x030A }, decomposed);

    const composed = try normalize(allocator, .nfc, decomposed);
    defer allocator.free(composed);
    try testing.expectEqualSlices(u21, &.{0x00C5}, composed);
}

test "compatibility decomposition" {
    const allocator = testing.allocator;

    const decomposed = try normalize(allocator, .nfkd, &.{0xFB01});
    defer allocator.free(decomposed);
    try testing.expectEqualSlices(u21, &.{ 'f', 'i' }, decomposed);

    const canonical = try normalize(allocator, .nfd, &.{0xFB01});
    defer allocator.free(canonical);
    try testing.expectEqualSlices(u21, &.{0xFB01}, canonical);
}

test "canonical order sorts combining marks" {
    const allocator = testing.allocator;

    // a + marking above (230) + marking below (220) reorders below first.
    const ordered = try normalize(allocator, .nfd, &.{ 'a', 0x0301, 0x0323 });
    defer allocator.free(ordered);
    try testing.expectEqualSlices(u21, &.{ 'a', 0x0323, 0x0301 }, ordered);
}

test "Hangul decomposes and composes algorithmically" {
    const allocator = testing.allocator;

    const decomposed = try normalize(allocator, .nfd, &.{0xAC01});
    defer allocator.free(decomposed);
    try testing.expectEqualSlices(u21, &.{ 0x1100, 0x1161, 0x11A8 }, decomposed);

    const composed = try normalize(allocator, .nfc, decomposed);
    defer allocator.free(composed);
    try testing.expectEqualSlices(u21, &.{0xAC01}, composed);
}

test "isNormalized" {
    try testing.expect(try isNormalized(testing.allocator, .nfc, &.{0x00C5}));
    try testing.expect(!try isNormalized(testing.allocator, .nfc, &.{ 'A', 0x030A }));
    try testing.expect(try isNormalized(testing.allocator, .nfd, &.{ 'A', 0x030A }));
}

test "the fast-path bounds hold in the tables" {
    for (0..first_combining_mark) |index| {
        const cp: u21 = @intCast(index);
        try testing.expectEqual(@as(u8, 0), tables.combining_class.get(cp));
        try testing.expectEqual(@as(u16, 0), tables.composition.get(cp));
    }
    for (0..first_decomposition) |index| {
        try testing.expectEqual(@as(u16, 0), tables.decomposition.get(@intCast(index)));
    }
    try testing.expectEqual(@as(u8, 230), combiningClass(first_combining_mark));
    try testing.expectEqual(@as(?u21, 0x00C0), composePair('A', first_combining_mark));

    const compatible = try normalize(testing.allocator, .nfkd, &.{first_decomposition});
    defer testing.allocator.free(compatible);
    try testing.expectEqualSlices(u21, &.{' '}, compatible);

    const unchanged = try normalize(testing.allocator, .nfkd, &.{first_decomposition - 1});
    defer testing.allocator.free(unchanged);
    try testing.expectEqualSlices(u21, &.{first_decomposition - 1}, unchanged);
}
