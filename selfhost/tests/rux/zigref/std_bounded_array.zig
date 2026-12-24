const std = @import("std");
const t = @import("t.zig");
fn st(r: anyerror!void) void {
    if (r) |_| t.mix(1) else |_| t.mix(-1);
}
fn sti(r: anyerror!void) void {
    if (r) |_| t.int(1) else |_| t.int(-1);
}
fn v(comptime T: type) T {
    return @truncate(@as(u64, @intCast(t.next(1000000))));
}
fn run(comptime T: type, comptime N: usize) !std.BoundedArray(T, N) {
    var p = try std.BoundedArray(T, N).init(0);
    t.mix(1);
    var i: usize = 0;
    while (i < 3000) : (i += 1) {
        const op = t.next(10);
        if (op < 4) {
            st(p.append(v(T)));
        } else if (op == 4) {
            const at = t.nx(p.len + 1);
            st(p.insert(at, v(T)));
        } else if (op == 5 and p.len > 0) {
            t.mix(@intCast(p.orderedRemove(t.nx(p.len))));
        } else if (op == 6 and p.len > 0) {
            t.mix(@intCast(p.swapRemove(t.nx(p.len))));
        } else if (op == 7) {
            if (p.pop()) |x| t.mix(@intCast(x)) else t.mix(-1);
        } else if (op == 8) {
            const x = v(T);
            st(p.appendNTimes(x, t.nx(5)));
        } else if (op == 9 and p.len > 0) {
            const at = t.nx(p.len);
            t.mix(@intCast(p.get(at)));
            p.set(at, v(T));
        }
        t.mixu(p.len);
        t.mixu(N - p.len);
        if (i % 500 == 0) t.show();
    }
    for (p.constSlice()) |x| t.mix(@intCast(x));
    t.show();
    return p;
}
const Rgb = struct { r: u8 = 0, g: u8 = 0, b: u8 = 0 };
pub fn main() !void {
    t.seed(3);
    const xs = try run(u64, 40);
    _ = try run(u8, 256);
    var ys = try std.BoundedArray(u64, 60).init(0);
    t.int(1);
    sti(ys.appendSlice(xs.constSlice()));
    sti(ys.appendSlice(xs.constSlice()));
    t.int(@intCast(ys.len));
    sti(ys.resize(61));
    sti(ys.resize(60));
    t.int(@intCast(ys.len));
    t.int(-1);
    t.int(1);
    var cs = try std.BoundedArray(Rgb, 3).init(0);
    for (0..4) |i| {
        if (cs.addOne()) |e| {
            t.int(@intCast(cs.len - 1));
            e.* = .{ .r = @intCast(10 + i), .b = @intCast(20 + i) };
        } else |_| t.int(-1);
    }
    t.int(cs.orderedRemove(0).r);
    t.int(cs.get(1).b);
    sti(cs.insert(1, .{ .r = 99 }));
    t.int(cs.get(2).b);
    _ = cs.swapRemove(0);
    t.int(cs.get(0).r);
    t.int(@intCast(cs.len));
}
