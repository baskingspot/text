//! Unicode character data and algorithms in Zig, generated from the Unicode
//! Character Database.
//!
//! `unicode` holds the character data: general categories, scripts, blocks,
//! UAX #31 identifiers, white space, and case mapping. `normalize` implements
//! the four normalization forms, `segment` implements UAX #29 grapheme, word,
//! and sentence boundaries, `linebreak` implements UAX #14, and `bidi`
//! implements UAX #9. Every table but the weights in `linebreak.words` comes
//! from the Unicode Character Database at the release `unicode.version` names.
//!
//! A code point is a `u21` from 0 through `unicode.max_code_point`, surrogates
//! included. Passing a larger value is a programming error.

const std = @import("std");
const testing = std.testing;

pub const bidi = @import("bidi.zig");
pub const linebreak = @import("linebreak.zig");
pub const normalize = @import("normalize.zig");
pub const segment = @import("segment.zig");
pub const unicode = @import("unicode.zig");

test {
    testing.refAllDecls(@This());
}
