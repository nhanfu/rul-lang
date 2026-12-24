const std = @import("std");
const t = @import("t.zig");
const C = std.math.Complex(f64);
fn n(x: f64) void {
    t.int(@intFromFloat(x * 1048576.0));
}
fn show(c: C) void {
    n(c.re);
    n(c.im);
}
pub fn main() void {
    const a = C.init(1.5, -2.25);
    const b = C.init(3, 4);
    show(a.add(b));
    show(a.sub(b));
    show(a.mul(b));
    show(a.div(b));
    show(a.conjugate());
    show(a.neg());
    show(a.mulbyi());
    show(b.reciprocal());
    n(b.magnitude());
    n(a.squaredMagnitude());
    const s = C.init(0.99, 0.13);
    var p = C.init(1, 0);
    for (0..200) |_| p = p.mul(s);
    show(p);
    show(p.div(p));
    t.seed(33);
    for (0..2000) |_| {
        const u = @as(f64, @floatFromInt(t.next(1000000))) / 1009.0;
        const v = @as(f64, @floatFromInt(t.next(1000000))) / 1013.0;
        t.mix(@intFromFloat(C.init(u, v).magnitude() * 8796093022208.0));
        t.mix(@intFromFloat(C.init(u / 1.0e150, v / 1.0e150).magnitude() * 1.0e150 * 1048576.0));
    }
    t.show();
    t.int(0);
    t.int(0);
    t.int(0);
}
