const std = @import("std");
const t = @import("t.zig");
var ms: std.AutoArrayHashMap(i64, i64) = undefined;
fn all() void {
    t.int(@intCast(ms.count()));
    for (ms.keys(), ms.values(), 0..) |k, v, i| {
        t.int(k);
        t.int(v);
        if (ms.getIndex(k) != i) t.int(-777);
    }
}
fn popped() void {
    if (ms.pop()) |e| {
        t.int(1);
        t.int(e.key);
        t.int(e.value);
    } else t.int(0);
}
fn b(x: bool) void {
    t.int(@intFromBool(x));
}
pub fn main() !void {
    ms = std.AutoArrayHashMap(i64, i64).init(t.gpa);
    popped();
    b(ms.swapRemove(1));
    b(ms.orderedRemove(1));
    ms.clearRetainingCapacity();
    all();
    for (0..9) |n| try ms.put(@intCast(n * 7), @intCast(n));
    all();
    const old = try ms.fetchPut(14, 50);
    b(old != null);
    t.int(old.?.value);
    all();
    b(ms.orderedRemove(0));
    all();
    try ms.put(0, 60);
    all();
    b(ms.swapRemove(7));
    all();
    try ms.put(7, 61);
    b(ms.swapRemove(7));
    b(ms.swapRemove(7));
    all();
    b(ms.orderedRemove(56));
    all();
    popped();
    ms.orderedRemoveAt(0);
    ms.swapRemoveAt(0);
    all();
    while (ms.count() > 0) popped();
    popped();
    try ms.put(5, 5);
    ms.orderedRemoveAt(0);
    all();
    for (0..70) |n| {
        const i: i64 = @intCast(n);
        try ms.put(-i, i);
    }
    all();
    ms.clearRetainingCapacity();
    b(ms.contains(-3));
    try ms.put(-3, 9);
    all();
}
