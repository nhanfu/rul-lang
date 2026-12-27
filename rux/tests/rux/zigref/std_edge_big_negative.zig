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
fn divide(v: i64, w: i64) !void {
    try x.set(v);
    try y.set(w);
    try r.divTrunc(&m, &x, &y);
    say(&r);
    say(&m);
    try r.divFloor(&m, &x, &y);
    say(&r);
    say(&m);
    try r.bitAnd(&x, &y);
    say(&r);
    try r.bitXor(&x, &y);
    say(&r);
    ord(x.order(y));
    ord(x.orderAbs(y));
}
fn right(v: i64, by: usize) !void {
    try x.set(v);
    try r.shiftRight(&x, by);
    say(&r);
}
fn near(v: i64, by: i64) !void {
    try x.set(v);
    try x.addScalar(&x, by);
    say(&x);
    small(&x);
}
pub fn main() !void {
    try setup();
    const top = std.math.maxInt(i64);
    const low = std.math.minInt(i64);
    try divide(7, 2);
    try divide(-7, 2);
    try divide(7, -2);
    try divide(-7, -2);
    try divide(-6, 2);
    try divide(-1, 5);
    try divide(1, -5);
    try divide(low, -1);
    try divide(low, top);
    try divide(top, low);
    try divide(low, low);
    try right(-1, 0);
    try right(-1, 1);
    try right(-1, 64);
    try right(-1, 1000);
    try right(-8, 3);
    try right(-8, 4);
    try right(-9, 3);
    try right(low, 63);
    try right(low, 64);
    try right(-4294967296, 32);
    try right(-4294967297, 32);
    try right(1, 1);
    try near(top, 0);
    try near(top, 1);
    try near(low, 0);
    try near(low, -1);
    try near(low, 1);
    try near(-1, 1);
    try x.set(-3);
    try r.pow(&x, 5);
    say(&r);
    try r.pow(&x, 6);
    say(&r);
    try x.set(-1);
    try r.pow(&x, 4294967295);
    say(&r);
    try r.pow(&x, 4294967294);
    say(&r);
    try x.set(-12);
    try y.set(18);
    try r.gcd(&x, &y);
    say(&r);
    try y.set(-18);
    try r.gcd(&x, &y);
    say(&r);
}
