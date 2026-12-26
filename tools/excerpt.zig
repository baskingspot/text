//! Cut `test/data` from the UCD conformance files.
//!
//! The grapheme, word, and sentence tests are small and stay whole. The others keep the start
//! of each `@Part` section, which holds the hand-picked cases, and an even
//! sample of the rest. Comments go, except the header with the release and the
//! license.
//!
//! Usage: excerpt UCD_DIR OUT_DIR

const std = @import("std");
const Io = std.Io;

const File = struct {
    path: []const u8,
    /// Data lines kept from the start of each section.
    head: usize = 0,
    /// After those, keep one data line in this many. A prime does not fall
    /// into step with the permutations the files list.
    stride: usize = 1,
};

const files = [_]File{
    .{ .path = "auxiliary/GraphemeBreakTest.txt" },
    .{ .path = "auxiliary/WordBreakTest.txt" },
    .{ .path = "auxiliary/SentenceBreakTest.txt" },
    .{ .path = "auxiliary/LineBreakTest.txt", .stride = 13 },
    .{ .path = "NormalizationTest.txt", .head = 40, .stride = 31 },
    .{ .path = "BidiTest.txt", .stride = 211 },
    .{ .path = "BidiCharacterTest.txt", .head = 200, .stride = 211 },
};

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 3) {
        std.debug.print("Usage: excerpt UCD_DIR OUT_DIR\n", .{});
        std.process.exit(2);
    }

    const ucd = try Io.Dir.cwd().openDir(init.io, args[1], .{});
    const out = try Io.Dir.cwd().openDir(init.io, args[2], .{});
    for (files) |file| {
        const data = try ucd.readFileAlloc(init.io, file.path, arena, .limited(32 << 20));
        try out.writeFile(init.io, .{
            .sub_path = Io.Dir.path.basename(file.path),
            .data = try excerpt(arena, file, data),
        });
    }
}

fn excerpt(arena: std.mem.Allocator, file: File, data: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var lines = std.mem.splitScalar(u8, data, '\n');

    // The header ends at the first bare comment line.
    while (lines.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, " \r");
        if (std.mem.eql(u8, line, "#")) break;
        try out.print(arena, "{s}\n", .{line});
    }
    try out.appendSlice(arena, "#\n# Cut from the complete file by tools/excerpt.zig.\n\n");

    // BidiTest.txt states the result once for the data lines that follow, so
    // write a directive only when a line under it survives.
    var levels: []const u8 = "";
    var order: []const u8 = "";
    var index: usize = 0;
    while (lines.next()) |raw| {
        const end = std.mem.findScalar(u8, raw, '#') orelse raw.len;
        const line = std.mem.trim(u8, raw[0..end], " \t\r");
        if (line.len == 0) continue;
        if (std.mem.startsWith(u8, line, "@Levels:")) {
            levels = line;
        } else if (std.mem.startsWith(u8, line, "@Reorder:")) {
            order = line;
        } else if (line[0] == '@') {
            index = 0;
            try out.print(arena, "{s}\n", .{line});
        } else {
            defer index += 1;
            if (index >= file.head and (index - file.head) % file.stride != 0) continue;
            for ([_]*[]const u8{ &levels, &order }) |directive| {
                if (directive.len > 0) try out.print(arena, "{s}\n", .{directive.*});
                directive.* = "";
            }
            try out.print(arena, "{s}\n", .{line});
        }
    }
    return out.items;
}
