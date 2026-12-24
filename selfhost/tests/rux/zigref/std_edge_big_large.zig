const std = @import("std");
const t = @import("t.zig");
const B = std.math.big.int.Managed;
var x: B = undefined;
var y: B = undefined;
var r: B = undefined;
var m: B = undefined;
fn say(p: *B) void {
    t.text(p.toString(t.gpa, 10, .lower) catch unreachable);
}
fn small(p: *B) void {
    if (p.toInt(i64)) |v| {
        t.int(1);
        t.int(v);
    } else |_| t.int(0);
}
fn ord(o: std.math.Order) void {
    t.int(switch (o) {
        .lt => -1,
        .eq => 0,
        .gt => 1,
    });
}
fn setup() !void {
    x = try B.init(t.gpa);
    y = try B.init(t.gpa);
    r = try B.init(t.gpa);
    m = try B.init(t.gpa);
}
fn b(v: bool) void {
    t.int(@intFromBool(v));
}
fn two(n: usize, d: i64) !void {
    try x.set(1);
    try x.shiftLeft(&x, n);
    try x.addScalar(&x, d);
}
pub fn main() !void {
    try setup();
    try two(4095, 0);
    t.int(@intCast(x.bitCountAbs()));
    say(&x);
    try y.addScalar(&x, -1);
    try r.add(&x, &y);
    t.int(@intCast(r.bitCountAbs()));
    say(&r);
    try y.divTrunc(&m, &r, &x);
    say(&y);
    say(&m);
    try r.sqrt(&x);
    say(&r);
    try r.shiftRight(&x, 4095);
    say(&r);
    try r.shiftRight(&x, 4096);
    say(&r);
    try two(2048, -1);
    try r.sqr(&x);
    say(&r);
    try y.copy(r.toConst());
    try m.sqrt(&y);
    b(m.eql(x));
    try y.addScalar(&y, -1);
    try m.sqrt(&y);
    ord(m.order(x));
    try y.addScalar(&y, 2);
    try m.sqrt(&y);
    b(m.eql(x));
    try two(64, -1);
    say(&x);
    try r.mul(&x, &x);
    say(&r);
    try r.addScalar(&x, 1);
    say(&r);
    r.negate();
    try r.add(&r, &x);
    say(&r);
    try two(96, 0);
    try r.addScalar(&x, -1);
    say(&r);
    try two(192, -1);
    try y.copy(x.toConst());
    try two(128, -1);
    try r.divTrunc(&m, &y, &x);
    say(&r);
    say(&m);
    try x.set(10);
    try r.pow(&x, 300);
    say(&r);
    try y.set(1000000007);
    try x.divFloor(&m, &r, &y);
    say(&x);
    say(&m);
}
