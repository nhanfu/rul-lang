const std = @import("std");
const t = @import("t.zig");
const C = std.math.Complex(f64);
var a: C = undefined;
var c: C = undefined;
fn kind(v: f64) i64 {
    if (std.math.isNan(v)) return 9;
    const k: i64 = if (v == 0) 1 else if (std.math.isInf(v)) 3 else 2;
    return if (std.math.signbit(v)) -k else k;
}
fn show(v: C) void {
    t.int(kind(v.re));
    t.int(kind(v.im));
}
fn run() void {
    show(a.add(c));
    show(a.sub(c));
    show(a.mul(c));
    show(a.div(c));
    show(c.div(a));
    show(a.conjugate());
    show(a.neg());
    show(a.mulbyi());
    show(a.reciprocal());
    t.int(kind(a.magnitude()));
    t.int(kind(a.squaredMagnitude()));
}
pub fn main() void {
    var big: f64 = 1.0e300;
    _ = &big;
    a = C.init(0, 0);
    c = C.init(3, 4);
    run();
    c = C.init(0, 0);
    run();
    a = C.init(big * big, 1);
    run();
    c = C.init(-1, 2);
    run();
    a = C.init(big, big);
    run();
    a = C.init(1 / big, -1 / big);
    run();
    a = C.init(-big * big, big * big);
    run();
    t.int(@intFromFloat(C.init(3, 4).magnitude() * 1000000.0));
    t.int(@intFromFloat(C.init(-3, 0).magnitude() * 1000000.0));
    t.int(@intFromFloat(C.init(1, 1).magnitude() * 9007199254740992.0));
}
