//! Inputs for tests that compare the package with a reference or a property.
//!
//! An alphabet holds the code points worth combining, usually one for each
//! property value a rule names. Repeat one to make it more likely. A failure
//! prints the smallest input that still fails and the seed of the run.

const std = @import("std");
const Allocator = std.mem.Allocator;
const testing = std.testing;

/// True when the input passes. `allocator` is an arena the caller resets.
pub const Check = fn (allocator: Allocator, input: []const u21) anyerror!bool;

/// Check every sequence of at most `max_len` code points of `alphabet`.
pub fn exhaustive(comptime check: Check, alphabet: []const u21, comptime max_len: usize) !void {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();

    for (0..max_len + 1) |len| {
        var digits: [max_len]usize = @splat(0);
        var input: [max_len]u21 = @splat(alphabet[0]);
        while (true) {
            try expect(check, &arena, input[0..len]);
            // Count up in base `alphabet.len`, least significant digit first.
            for (0..len) |place| {
                digits[place] = (digits[place] + 1) % alphabet.len;
                input[place] = alphabet[digits[place]];
                if (digits[place] != 0) break;
            } else break;
        }
    }
}

/// Check `count` random sequences of at most `max_len` code points.
pub fn random(
    comptime check: Check,
    alphabet: []const u21,
    comptime max_len: usize,
    count: usize,
) !void {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var prng: std.Random.DefaultPrng = .init(testing.random_seed);
    const rng = prng.random();

    for (0..count) |_| {
        var buffer: [max_len]u21 = undefined;
        const input = buffer[0..rng.uintAtMost(usize, max_len)];
        for (input, 0..) |*cp, index| {
            // Runs matter to every algorithm here, and independent draws
            // rarely make a long one.
            const repeat = index > 0 and rng.uintLessThan(u8, 4) == 0;
            const other = alphabet[rng.uintLessThan(usize, alphabet.len)];
            cp.* = if (repeat) input[index - 1] else other;
        }
        try expect(check, &arena, input);
    }
}

fn expect(comptime check: Check, arena: *std.heap.ArenaAllocator, input: []const u21) !void {
    if (try passes(check, arena, input)) return;

    const smallest = try testing.allocator.dupe(u21, input);
    defer testing.allocator.free(smallest);
    const len = try shrink(check, arena, smallest);
    std.debug.print("fails for {{", .{});
    for (smallest[0..len]) |cp| std.debug.print(" 0x{X:0>4},", .{cp});
    std.debug.print(" }} (seed 0x{x})\n", .{testing.random_seed});
    return error.TestUnexpectedResult;
}

fn passes(comptime check: Check, arena: *std.heap.ArenaAllocator, input: []const u21) !bool {
    _ = arena.reset(.retain_capacity);
    return check(arena.allocator(), input);
}

/// Drop ever smaller pieces while the input still fails. Returns the length
/// that is left.
fn shrink(comptime check: Check, arena: *std.heap.ArenaAllocator, input: []u21) !usize {
    var len = input.len;
    var piece = len / 2;
    while (piece > 0) : (piece /= 2) {
        var start: usize = 0;
        while (start + piece <= len) {
            const candidate = try testing.allocator.alloc(u21, len - piece);
            defer testing.allocator.free(candidate);
            @memcpy(candidate[0..start], input[0..start]);
            @memcpy(candidate[start..], input[start + piece .. len]);
            if (try passes(check, arena, candidate)) {
                start += piece;
            } else {
                @memcpy(input[0..candidate.len], candidate);
                len = candidate.len;
            }
        }
    }
    return len;
}

test "a failure shrinks to the part that matters" {
    const notBeforeB = struct {
        fn check(_: Allocator, input: []const u21) !bool {
            return std.mem.find(u21, input, &.{ 'a', 'b' }) == null;
        }
    }.check;
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var input = [_]u21{ 'x', 'a', 'x', 'x', 'a', 'b', 'x' };
    const len = try shrink(notBeforeB, &arena, &input);
    try testing.expectEqualSlices(u21, &.{ 'a', 'b' }, input[0..len]);
}
