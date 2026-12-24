const std = @import("std");
const t = @import("t.zig");
const E = error{ One, Two };
fn code(e: E) i64 {
    return switch (e) {
        error.One => 1,
        error.Two => 2,
    };
}
fn some(o: anytype) void {
    t.int(@intFromBool(o != null));
}
fn good(r: anytype) void {
    t.int(if (r) |_| 1 else |_| 0);
}
fn show(v: i64) void {
    var o: ?i64 = v;
    some(o);
    t.int(o.?);
    t.int(o orelse 5);
    t.int(o.?);
    o = null;
    some(o);
    t.int(o orelse v);
    var r: E!i64 = v;
    good(r);
    t.int(r catch unreachable);
    t.int(r catch 5);
    r = error.One;
    good(r);
    t.int(r catch v);
    if (r) |_| {} else |e| t.int(code(e));
}
pub fn main() void {
    show(0);
    show(-1);
    show(std.math.maxInt(i64));
    show(std.math.minInt(i64));
    var b: ?u8 = 0;
    some(b);
    t.int(b orelse 9);
    b = 255;
    t.int(b.?);
    b = null;
    t.int(b orelse 0);
    var e: E!u8 = 0;
    good(e);
    t.int(e catch 9);
    e = 255;
    t.int(e catch unreachable);
    e = error.Two;
    t.int(e catch 0);
    if (e) |_| {} else |x| t.int(code(x));
    e = 4;
    t.int(e catch unreachable);
}
