const std = @import("std");
const t = @import("t.zig");
const E = struct { x: i64, y: i64 };
var ms = std.MultiArrayList(E){};
const By = struct {
    keys: []i64,
    pub fn lessThan(c: @This(), a: usize, b: usize) bool {
        return c.keys[a] < c.keys[b];
    }
};
fn sort() void {
    ms.sort(By{ .keys = ms.items(.x) });
}
fn all() void {
    t.int(@intCast(ms.len));
    for (0..ms.len) |i| {
        const e = ms.get(i);
        t.int(e.x);
        t.int(e.y);
    }
}
fn popped() void {
    if (ms.pop()) |e| {
        t.int(1);
        t.int(e.x);
        t.int(e.y);
    } else t.int(0);
}
pub fn main() !void {
    popped();
    sort();
    all();
    t.st(ms.insert(t.gpa, 0, .{ .x = 1, .y = 2 }));
    sort();
    all();
    ms.orderedRemove(0);
    all();
    try ms.append(t.gpa, .{ .x = 1, .y = 2 });
    ms.swapRemove(0);
    all();
    for (0..8) |i| try ms.append(t.gpa, .{ .x = @intCast(i % 3), .y = @intCast(i) });
    try ms.insert(t.gpa, 8, .{ .x = 1, .y = 8 });
    all();
    while (ms.len < 16) try ms.append(t.gpa, .{ .x = @intCast(ms.len % 3), .y = @intCast(ms.len) });
    try ms.insert(t.gpa, 0, .{ .x = 0, .y = 16 });
    all();
    sort();
    all();
    ms.orderedRemove(0);
    ms.orderedRemove(ms.len - 1);
    ms.swapRemove(0);
    ms.swapRemove(ms.len - 1);
    all();
    popped();
    ms.shrinkRetainingCapacity(2);
    all();
    popped();
    popped();
    popped();
}
