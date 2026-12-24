const std = @import("std");
const t = @import("t.zig");
const u = std.unicode;
fn show(c: u21) void {
    var b: [4]u8 = undefined;
    const got = u.utf8Encode(c, &b);
    t.int(if (got) |n| n else |e| if (e == error.CodepointTooLarge) -1 else -2);
    t.int(if (u.utf8CodepointSequenceLength(c)) |n| n else |_| -1);
    t.int(@intFromBool(u.utf8ValidCodepoint(c)));
    if (got) |n| {
        for (b[0..n]) |x| t.int(x);
        t.int(u.utf8Decode(b[0..n]) catch unreachable);
    } else |_| {}
}
pub fn main() void {
    show(0);
    show(1);
    show(127);
    show(128);
    show(2047);
    show(2048);
    show(55295);
    show(55296);
    show(56319);
    show(56320);
    show(57343);
    show(57344);
    show(65533);
    show(65535);
    show(65536);
    show(1114111);
    show(1114112);
    show(2097151);
}
