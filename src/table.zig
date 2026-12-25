//! The lookup table behind every property.
//!
//! A key has three parts: the high bits pick a row of `mid`, the middle bits
//! pick a leaf in that row, and the low bits pick a value in the leaf. Most
//! rows and leaves repeat, so the generator stores each distinct one once.

const std = @import("std");

/// The keys one leaf covers.
pub const leaf_len = 16;
/// The leaves one row of `mid` covers.
pub const row_len = 32;

pub fn Table(comptime Value: type) type {
    return struct {
        top: []const u8,
        /// The offset of a leaf in `values`.
        mid: []const u16,
        values: []const Value,

        const Self = @This();

        pub fn get(self: Self, key: u21) Value {
            const row: usize = self.top[key / (leaf_len * row_len)];
            const leaf: usize = self.mid[row * row_len + key / leaf_len % row_len];
            return self.values[leaf + key % leaf_len];
        }

        /// A set of code points packs eight of them into each value.
        pub fn contains(self: Self, cp: u21) bool {
            return self.get(cp / 8) >> @intCast(cp % 8) & 1 != 0;
        }
    };
}

/// The row of a sparse table that starts with `key`. The rows ascend.
pub fn find(
    comptime len: usize,
    rows: []const [len]u21,
    key: []const u21,
) ?*const [len]u21 {
    var low: usize = 0;
    var high = rows.len;
    while (low < high) {
        const mid = low + (high - low) / 2;
        switch (std.mem.order(u21, key, rows[mid][0..key.len])) {
            .lt => high = mid,
            .gt => low = mid + 1,
            .eq => return &rows[mid],
        }
    }
    return null;
}
