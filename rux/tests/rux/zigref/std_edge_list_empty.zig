const std = @import("std");
const t = @import("t.zig");
fn all(p: anytype) void {
    t.int(@intCast(p.items.len));
    for (p.items) |x| t.int(@intCast(x));
}
pub fn main() !void {
    var xs = std.ArrayList(i64).init(t.gpa);
    var ys = std.ArrayList(i64).init(t.gpa);
    var bs = std.ArrayList(u8).init(t.gpa);
    t.int(if (xs.pop()) |_| 1 else 0);
    xs.clearRetainingCapacity();
    all(xs);
    t.st(xs.appendSlice(ys.items));
    t.st(xs.appendNTimes(5, 0));
    t.st(xs.resize(0));
    xs.shrinkRetainingCapacity(0);
    all(xs);
    try xs.append(-9);
    t.int(xs.orderedRemove(0));
    t.int(if (xs.pop()) |_| 1 else 0);
    try xs.append(8);
    t.int(xs.swapRemove(0));
    t.int(if (xs.pop()) |_| 1 else 0);
    t.st(xs.insert(0, 7));
    t.int(xs.getLast());
    t.st(ys.appendSlice(xs.items));
    all(ys);
    t.int(if (bs.pop()) |_| 1 else 0);
    t.st(bs.insert(0, 255));
    const b = bs.pop();
    t.int(if (b) |_| 1 else 0);
    t.int(b.?);
    t.int(if (bs.pop()) |_| 1 else 0);
}
