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
const C = struct { u8, []const u8 };
const list = [_]C{
    .{ 10, "" },
    .{ 10, "-" },
    .{ 10, "_" },
    .{ 10, "-_" },
    .{ 10, "0" },
    .{ 10, "-0" },
    .{ 10, "000" },
    .{ 10, "+1" },
    .{ 10, "--1" },
    .{ 10, "1-" },
    .{ 10, " 1" },
    .{ 10, "1_0_" },
    .{ 10, "a" },
    .{ 16, "g" },
    .{ 16, "fF" },
    .{ 16, "0x1" },
    .{ 2, "2" },
    .{ 2, "-101" },
    .{ 36, "zZ" },
    .{ 35, "z" },
    .{ 8, "8" },
    .{ 8, "777777777777777777777777" },
};
pub fn main() !void {
    try setup();
    for (list) |c| {
        if (x.setString(c[0], c[1])) |_| {
            t.int(1);
            say(&x);
            b(x.eqlZero());
        } else |e| t.int(if (e == error.InvalidCharacter) -2 else -3);
    }
}
