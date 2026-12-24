const std = @import("std");
const t = @import("t.zig");
fn all(p: anytype) void {
    t.int(@intCast(p.count));
    for (0..p.count) |i| t.mix(@intCast(p.peekItem(i)));
    t.show();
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
fn run(comptime T: type, comptime n: usize) void {
    var q = std.fifo.LinearFifo(T, .{ .Static = n }).init();
    const p = &q;
    front(p);
    all(p);
    for (0..n + 1) |i| t.mix(if (p.writeItem(@truncate(i + 1))) |_| 1 else |_| -1);
    t.st(p.unget(&.{99}));
    t.int(@intCast(p.writableLength()));
    all(p);
    front(p);
    t.st(p.unget(&.{98}));
    t.st(p.unget(&.{97}));
    front(p);
    t.st(p.writeItem(96));
    t.st(p.writeItem(95));
    all(p);
    p.discard(0);
    p.discard(n);
    t.int(@intCast(p.writableLength()));
    front(p);
    t.st(p.unget(&.{94}));
    t.st(p.writeItem(93));
    all(p);
}
pub fn main() void {
    t.seed(1);
    run(u63, 4);
    run(u63, 5);
    run(u8, 256);
    run(u8, 255);
    run(u63, 1);
}
