const std = @import("std");
const t = @import("t.zig");
fn all(p: anytype) void {
    t.int(@intCast(p.len));
    for (p.constSlice()) |x| t.int(@intCast(x));
}
pub fn main() !void {
    var xs = try std.BoundedArray(u8, 4).init(0);
    var ys = try std.BoundedArray(u8, 2).init(0);
    for (0..5) |i| t.st(xs.append(@intCast(10 + i)));
    all(&xs);
    t.st(xs.insert(0, 1));
    t.st(xs.insert(4, 1));
    t.st(xs.appendNTimes(1, 1));
    t.st(xs.appendNTimes(1, 0));
    t.st(xs.appendSlice(ys.constSlice()));
    try ys.append(200);
    t.st(xs.appendSlice(ys.constSlice()));
    all(&xs);
    t.int(if (xs.pop()) |_| 1 else 0);
    t.st(xs.appendSlice(ys.constSlice()));
    all(&xs);
    _ = xs.orderedRemove(1);
    t.st(xs.insert(3, 77));
    t.int(@intCast(xs.capacity() - xs.len));
    all(&xs);
    var ws = try std.BoundedArray(u8, 256).init(0);
    t.int(1);
    t.st(ws.appendNTimes(3, 256));
    t.st(ws.append(4));
    t.int(@intCast(ws.len));
    _ = ws.orderedRemove(255);
    t.st(ws.insert(255, 9));
    t.int(ws.get(255));
    t.st(ws.insert(0, 9));
}
