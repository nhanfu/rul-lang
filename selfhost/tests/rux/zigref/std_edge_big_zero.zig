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
fn with(v: i64) !void {
    try x.set(0);
    try y.set(v);
    try r.add(&x, &y);
    say(&r);
    try r.sub(&x, &y);
    say(&r);
    try r.sub(&y, &y);
    say(&r);
    b(r.eqlZero());
    try r.mul(&x, &y);
    say(&r);
    try r.bitAnd(&x, &y);
    say(&r);
    try r.bitOr(&x, &y);
    say(&r);
    try r.bitXor(&y, &y);
    say(&r);
    ord(x.order(y));
    ord(y.orderAbs(x));
    if (v != 0) {
        try r.divTrunc(&m, &x, &y);
        say(&r);
        say(&m);
        try r.divFloor(&m, &x, &y);
        say(&r);
        say(&m);
        try r.gcd(&x, &y);
        say(&r);
        try r.gcd(&y, &x);
        say(&r);
    }
    try r.pow(&y, 0);
    say(&r);
    try r.pow(&y, 1);
    say(&r);
}
pub fn main() !void {
    try setup();
    say(&x);
    small(&x);
    t.int(@intCast(x.bitCountAbs()));
    b(x.isOdd());
    try with(0);
    try with(1);
    try with(-1);
    try with(12);
    try with(std.math.minInt(i64));
    try x.set(0);
    try r.pow(&x, 5);
    say(&r);
    try r.sqr(&x);
    say(&r);
    try r.sqrt(&x);
    say(&r);
    try r.shiftLeft(&x, 100);
    say(&r);
    try r.shiftRight(&x, 100);
    say(&r);
    x.negate();
    say(&x);
    try y.set(0);
    ord(x.order(y));
    b(x.eql(y));
    x.abs();
    small(&x);
}
