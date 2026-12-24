const t = @import("t.zig");
const P = struct { x: i64, y: i64 };
fn half(x: i64) error{Odd}!i64 {
    if (@rem(x, 2) == 1) return error.Odd;
    return @divTrunc(x, 2);
}
pub fn main() void {
    var o: ?i64 = null;
    t.int(@intFromBool(o != null));
    t.int(o orelse 5);
    o = 9;
    t.int(@intFromBool(o != null));
    t.int(o.?);
    t.int(o orelse 5);
    t.int(o.?);
    o = null;
    t.int(@intFromBool(o != null));
    var b: ?u8 = 255;
    t.int(b.?);
    b = null;
    t.int(b orelse 3);
    const p: ?P = .{ .x = 4, .y = 5 };
    if (p) |q| t.int(q.x * 10 + q.y);
    var r = half(10);
    t.int(1);
    t.int(r catch 0);
    r = half(11);
    t.int(0);
    t.int(if (r) |_| 0 else |_| 7);
    t.int(r catch -1);
}
