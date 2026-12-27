const std = @import("std");
const t = @import("t.zig");
fn all(p: anytype) void {
    t.int(@intCast(p.items.len));
    for (p.items) |x| t.int(@intCast(x));
}
pub fn main() !void {
    var xs = std.ArrayList(i64).init(t.gpa);
    for (0..9) |i| try xs.append(@intCast(i * i));
    t.int(xs.orderedRemove(0));
    all(xs);
    t.int(xs.orderedRemove(xs.items.len - 1));
    all(xs);
    t.int(xs.swapRemove(0));
    all(xs);
    t.int(xs.swapRemove(xs.items.len - 1));
    all(xs);
    try xs.insert(xs.items.len, -1);
    try xs.insert(0, -2);
    all(xs);
    xs.shrinkRetainingCapacity(2);
    all(xs);
}
