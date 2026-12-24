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
fn root(v: i64) !void {
    try x.set(v);
    if (r.sqrt(&x)) |_| {
        t.int(1);
        say(&r);
    } else |e| t.int(if (e == error.SqrtOfNegativeNumber) -2 else -9);
}
pub fn main() !void {
    try setup();
    try root(0);
    try root(1);
    try root(2);
    try root(3);
    try root(4);
    try root(-1);
    try root(-4);
    try root(std.math.minInt(i64));
    try root(std.math.maxInt(i64));
}
