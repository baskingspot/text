//! One paragraph resolved as one line, for the tests of `text.bidi`.

const std = @import("std");
const Allocator = std.mem.Allocator;

const text = @import("text");
const bidi = text.bidi;

pub const Resolved = struct {
    paragraph_level: u8,
    /// What a character that X9 removes has here is not up to UAX #9.
    levels: []const u8,
    /// Without the characters that X9 removes.
    order: []const usize,
};

pub fn resolve(arena: Allocator, input: []const u21, direction: bidi.Direction) !Resolved {
    const levels = try arena.alloc(u8, input.len);
    const scratch = try arena.alloc(bidi.Scratch, input.len);
    const paragraph_level = bidi.resolve(input, direction, scratch, levels);
    return .{
        .paragraph_level = paragraph_level,
        .levels = levels,
        .order = try reorder(arena, input, paragraph_level, levels),
    };
}

/// The visual order of a line, without the characters that X9 removes.
pub fn reorder(
    arena: Allocator,
    line: []const u21,
    paragraph_level: u8,
    levels: []u8,
) ![]const usize {
    const order = try arena.alloc(usize, line.len);
    bidi.reorder(line, paragraph_level, levels, order);
    var kept: std.ArrayList(usize) = .initBuffer(order);
    for (order) |index| if (!bidi.isRemoved(line[index])) kept.appendAssumeCapacity(index);
    return kept.items;
}
