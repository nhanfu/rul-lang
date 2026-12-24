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
fn code(e: anyerror) i64 {
    return if (e == error.InvalidBase) -3 else -9;
}
fn read(base: u8) void {
    t.int(if (x.setString(base, "101")) |_| 1 else |e| code(e));
    if (y.toString(t.gpa, base, .lower)) |s| {
        t.int(1);
        t.text(s);
    } else |e| t.int(code(e));
}
pub fn main() !void {
    try setup();
    try y.set(40);
    read(2);
    read(36);
    read(1);
    read(0);
    read(37);
    read(255);
    read(10);
}
