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
pub fn main() !void {
    var xs = std.fifo.LinearFifo(i64, .Dynamic).init(t.gpa);
    front(&xs);
    back(&xs);
    all(&xs);
    try xs.unget(&.{1});
    back(&xs);
    back(&xs);
    front(&xs);
    try xs.writeItem(2);
    front(&xs);
    front(&xs);
    try xs.unget(&.{3});
    front(&xs);
    try xs.writeItem(4);
    back(&xs);
    all(&xs);
    try xs.unget(&.{5});
    try xs.writeItem(6);
    t.int(xs.peekItem(0));
    t.int(xs.peekItem(xs.count - 1));
    all(&xs);
}
