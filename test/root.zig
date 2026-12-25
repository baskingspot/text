//! The tests `just test` runs against the public API.

test {
    _ = @import("conformance.zig");
    _ = @import("generate.zig");
    _ = @import("normalize.zig");
    _ = @import("segment.zig");
}
