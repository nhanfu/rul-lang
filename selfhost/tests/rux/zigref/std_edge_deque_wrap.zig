const std = @import("std");
const t = @import("t.zig");
fn all(p: anytype) void {
    t.int(@intCast(p.count));
    for (0..p.count) |i| t.int(@intCast(p.peekItem(i)));
}
fn back(p: anytype) void {
    if (p.count == 0) return t.int(0);
    t.int(1);
    t.int(@intCast(p.peekItem(p.count - 1)));
    p.count -= 1;
}
fn front(p: anytype) void {
    if (p.readItem()) |x| {
        t.int(1);
        t.int(@intCast(x));
    } else t.int(0);
}
fn run(comptime T: type) !void {
    var q = std.fifo.LinearFifo(T, .Dynamic).init(t.gpa);
    const p = &q;
    for (0..8) |i| try p.writeItem(@intCast(i));
    for (0..5) |i| {
        front(p);
        try p.writeItem(@intCast(20 + i));
    }
    all(p);
    try p.writeItem(30);
    all(p);
    while (p.count < 16) try p.unget(&.{@as(T, @intCast(40 + p.count))});
    all(p);
    try p.unget(&.{60});
    back(p);
    back(p);
    front(p);
    all(p);
    while (p.count > 0) {
        front(p);
        back(p);
    }
    front(p);
    back(p);
}
pub fn main() !void {
    try run(i64);
    try run(u8);
}
