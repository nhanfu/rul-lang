const std = @import("std");
const t = @import("t.zig");
fn all(p: anytype) void {
    t.int(@intCast(p.len));
    for (p.constSlice()) |x| t.int(@intCast(x));
}
pub fn main() !void {
    var zs = try std.BoundedArray(i64, 0).init(0);
    t.int(1);
    t.int(@intCast(zs.capacity() - zs.len));
    t.int(if (zs.pop()) |_| 1 else 0);
    t.st(zs.append(1));
    t.st(zs.appendNTimes(1, 0));
    t.st(zs.appendNTimes(1, 1));
    t.st(zs.resize(0));
    t.st(zs.resize(1));
    all(&zs);
    var xs = try std.BoundedArray(i64, 3).init(0);
    t.int(1);
    t.int(if (xs.pop()) |_| 1 else 0);
    t.st(xs.appendSlice(zs.constSlice()));
    t.st(xs.insert(0, 6));
    t.int(xs.orderedRemove(0));
    all(&xs);
    try xs.append(7);
    t.int(xs.swapRemove(0));
    all(&xs);
    xs.clear();
    t.int(if (xs.pop()) |_| 1 else 0);
    t.int(@intCast(xs.capacity() - xs.len));
}
