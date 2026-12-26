//! The tests `just test` runs against the public API.

test {
    _ = @import("bidi.zig");
    _ = @import("conformance.zig");
    _ = @import("generate.zig");
    _ = @import("linebreak.zig");
    _ = @import("normalize.zig");
    _ = @import("segment.zig");
}
