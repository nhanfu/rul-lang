const std = @import("std");
const t = @import("t.zig");
const u = std.unicode;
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
fn first(s: []const u8) !i64 {
    const n = try u.utf8ByteSequenceLength(s[0]);
    if (n > s.len) return error.TruncatedInput;
    return try u.utf8Decode(s[0..n]);
}
fn walk(s: []const u8) void {
    t.mix(if (u.utf8CountCodepoints(s)) |n| @intCast(n) else |e| code(e));
    t.mix(@intFromBool(u.utf8ValidateSlice(s)));
    if (s.len > 0) {
        t.mix(first(s) catch |e| code(e));
        t.mix(if (u.utf8ByteSequenceLength(s[0])) |n| n else |e| code(e));
    }
}
pub fn main() void {
    t.seed(41);
    var b: [8]u8 = undefined;
    var c: i64 = 0;
    while (c < 1114200) : (c = c + 1 + @divTrunc(c, 1000)) {
        const n = u.utf8Encode(@intCast(c), &b) catch |e| {
            t.mix(if (e == error.CodepointTooLarge) -1 else -2);
            t.mix(@intFromBool(u.utf8ValidCodepoint(@intCast(c))));
            continue;
        };
        t.mix(n);
        t.mix(u.utf8Decode(b[0..n]) catch unreachable);
        t.mix(b[n - 1]);
        t.mix(@intFromBool(u.utf8ValidCodepoint(@intCast(c))));
    }
    t.show();
    for (0..256) |x| for (0..256) |d| {
        b[0] = @intCast(x);
        b[1] = @intCast(d);
        b[2] = @intCast(128 + (x * 7 + d) % 64);
        b[3] = @intCast(128 + d % 80);
        walk(b[0..4]);
    };
    t.show();
    for (0..20000) |_| {
        const n = t.nx(7);
        for (0..n) |i| {
            const k = t.next(6);
            var x = t.next(128);
            if (k == 1) x = 128 + t.next(64);
            if (k == 2) x = 192 + t.next(32);
            if (k == 3) x = 224 + t.next(16);
            if (k == 4) x = 240 + t.next(16);
            if (k == 5 and i > 0) x = 128 + t.next(64);
            b[i] = @intCast(x);
        }
        walk(b[0..n]);
    }
    t.show();
}
