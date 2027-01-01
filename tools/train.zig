//! Fits the weights of `linebreak.words` to the breaks that `words.py` marked:
//! zig build train -Doptimize=safe -- TEXT BITS src/linebreak/words.bin
//! Each language gets a table of 2^BITS weights, which take half a byte each.

const std = @import("std");
const mem = std.mem;

const words = @import("text").linebreak.words;

const epochs = 6;
const averaged = 2;
const rate = 0.15;
/// The value of a weight of one.
const unit = 0.3;

const Example = struct { window: words.Window, breaks: bool };
const Examples = std.EnumArray(words.Language, std.ArrayList(Example));

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 4) return error.ExpectedTextBitsAndOutput;
    const cwd: std.Io.Dir = .cwd();
    const text = try cwd.readFileAlloc(init.io, args[1], arena, .unlimited);
    const bits = try std.fmt.parseInt(u5, args[2], 10);

    var examples: Examples = .initFill(.empty);
    var lines = mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |line| try read(arena, &examples, line);
    var output: std.ArrayList(u8) = .empty;
    for (std.enums.values(words.Language)) |language| {
        const list = examples.getPtr(language).items;
        const weights = try fit(arena, list, bits);
        const table = try output.addManyAsSlice(arena, weights.len / 2);
        for (table, 0..) |*pair, i| {
            const low: u8 = @as(u4, @bitCast(quantize(weights[2 * i])));
            const high: u8 = @as(u4, @bitCast(quantize(weights[2 * i + 1])));
            pair.* = high << 4 | low;
        }
        std.debug.print("{t}: {d} places\n", .{ language, list.len });
    }
    try cwd.writeFile(init.io, .{ .sub_path = args[3], .data = output.items });
}

fn read(arena: mem.Allocator, examples: *Examples, marked: []const u8) !void {
    const run = try mem.replaceOwned(u8, arena, marked, "|", "");
    var start: usize = 0;
    var ends = mem.splitScalar(u8, marked, '|');
    while (ends.next()) |word| {
        var i = start;
        while (i < start + word.len) : (i += 3) {
            const place = words.Place.at(run, i) orelse continue;
            try examples.getPtr(place.language).append(
                arena,
                .{ .window = place.window, .breaks = i == start },
            );
        }
        start += word.len;
    }
}

fn quantize(weight: f32) i4 {
    return @intFromFloat(std.math.clamp(@round(weight / unit), -8, 7));
}

// Logistic regression with AdaGrad. Predict with the rounded weights but move
// the exact ones, so that training makes up for the rounding.
fn fit(arena: mem.Allocator, examples: []Example, bits: u5) ![]f32 {
    const weights = try arena.alloc(f32, @as(usize, 1) << bits);
    const slopes = try arena.alloc(f32, weights.len);
    const sums = try arena.alloc(f64, weights.len);
    @memset(weights, 0);
    @memset(slopes, 1);
    @memset(sums, 0);
    var rng: std.Random.DefaultPrng = .init(1);
    var samples: f64 = 0;
    for (0..epochs) |epoch| {
        rng.random().shuffle(Example, examples);
        const step = rate * (1 - 0.9 * @as(f32, @floatFromInt(epoch)) / epochs);
        for (examples, 0..) |example, count| {
            const places = words.indices(example.window, bits);
            var sum: f32 = 0;
            for (places) |i| sum += unit * @as(f32, @floatFromInt(quantize(weights[i])));
            const slope = 1 / (1 + @exp(-sum)) - @as(f32, if (example.breaks) 1 else 0);
            for (places) |i| {
                slopes[i] += slope * slope;
                weights[i] -= step * slope / @sqrt(slopes[i]);
            }
            // The last weights swing with the last examples.
            if (epoch + averaged < epochs or count % 50_000 != 0) continue;
            for (sums, weights) |*total, weight| total.* += weight;
            samples += 1;
        }
    }
    for (weights, sums) |*weight, total| weight.* = @floatCast(total / samples);
    return weights;
}
