const std = @import("std");
const t = @import("t.zig");
const u = std.unicode;
const list = [_][]const u8{
    "",
    "\x00",
    "\x7f",
    "\x80",
    "\xbf",
    "\xc0",
    "\xc0\x80",
    "\xc1\xbf",
    "\xc2\x80",
    "\xc2",
    "\xc2\x7f",
    "\xc2\xc0",
    "\xdf\xbf",
    "\xe0\x80\x80",
    "\xe0\x9f\xbf",
    "\xe0\xa0\x80",
    "\xe0\xa0",
    "\xe0",
    "\xe0 \x80",
    "\xe0\xa0 ",
    "\xed\x9f\xbf",
    "\xed\xa0\x80",
    "\xed\xbf\xbf",
    "\xee\x80\x80",
    "\xef\xbf\xbf",
    "\xef\xbb\xbf",
    "\xf0\x80\x80\x80",
    "\xf0\x8f\xbf\xbf",
    "\xf0\x90\x80\x80",
    "\xf0\x90\x80",
    "\xf0\x90\x80A",
    "\xf0\x90A\x80",
    "\xf4\x8f\xbf\xbf",
    "\xf4\x90\x80\x80",
    "\xf5\x80\x80\x80",
    "\xf7\xbf\xbf\xbf",
    "\xf8\x88\x80\x80\x80",
    "\xff",
    "\xfe\xff",
    "abcdefgh\xc3",
    "abcdefg\xc3\xa9",
    "abcdefgh\xe2\x82\xac!",
    "0123456789abcdef0123456789abcdef\x80",
    "0123456789abcdef0123456789abcde\xf0\x9f\x98\x80",
    "\xc3\xa9\xe2\x82\xac\xf0\x9f\x98\x80\x00",
};
fn code(e: anyerror) i64 {
    return switch (e) {
        error.Utf8InvalidStartByte => -1,
        error.TruncatedInput => -2,
        error.Utf8ExpectedContinuation => -3,
        error.Utf8OverlongEncoding => -4,
        error.Utf8EncodesSurrogateHalf => -5,
        error.Utf8CodepointTooLarge => -6,
        else => -99,
    };
}
fn first(b: []const u8) !i64 {
    const n = try u.utf8ByteSequenceLength(b[0]);
    if (n > b.len) return error.TruncatedInput;
    return try u.utf8Decode(b[0..n]);
}
pub fn main() void {
    for (list) |b| {
        t.int(@intFromBool(u.utf8ValidateSlice(b)));
        t.int(if (u.utf8CountCodepoints(b)) |n| @intCast(n) else |e| code(e));
        if (b.len > 0) {
            t.int(if (u.utf8ByteSequenceLength(b[0])) |n| n else |e| code(e));
            t.int(first(b) catch |e| code(e));
        }
    }
}
