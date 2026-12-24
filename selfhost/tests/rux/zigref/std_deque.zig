const std = @import("std");
const t = @import("t.zig");
fn v(comptime T: type) T {
    return @truncate(@as(u64, @intCast(t.next(1000000))));
}
const Rgb = struct { r: u8, g: u8, b: u8 };
fn Q(comptime T: type) type {
    return std.fifo.LinearFifo(T, .Dynamic);
}
// Zig 0.14 has no std.Deque: LinearFifo gives both ends but popBack and at(back), which peekItem and count give.
fn run(comptime T: type) !void {
    var p = Q(T).init(t.gpa);
    var i: usize = 0;
    while (i < 6000) : (i += 1) {
        const op = t.next(9);
        if (op < 3) {
            try p.writeItem(v(T));
            t.mix(1);
        } else if (op < 5) {
            try p.unget(&[_]T{v(T)});
            t.mix(1);
        } else if (op < 7) {
            if (p.readItem()) |x| t.mix(@intCast(x)) else t.mix(-1);
        } else if (op == 7) {
            if (p.count > 0) {
                t.mix(@intCast(p.peekItem(p.count - 1)));
                p.count -= 1;
            } else t.mix(-1);
        } else if (p.count > 0) {
            t.mix(@intCast(p.peekItem(t.nx(p.count))));
            t.mix(@intCast(p.peekItem(0)));
            t.mix(@intCast(p.peekItem(p.count - 1)));
        }
        t.mixu(p.count);
        if (i % 1000 == 0) t.show();
    }
    for (0..p.count) |j| t.mix(@intCast(p.peekItem(j)));
    t.show();
}
pub fn main() !void {
    t.seed(2);
    try run(u64);
    try run(u8);
    var cs = Q(Rgb).init(t.gpa);
    for (0..20) |i| {
        const e = Rgb{ .r = @intCast(i), .g = @intCast(2 * i), .b = @intCast(3 * i) };
        if (i % 3 == 0) try cs.unget(&[_]Rgb{e}) else try cs.writeItem(e);
    }
    while (cs.count > 0) {
        t.mix(cs.peekItem(0).b);
        const e = cs.peekItem(cs.count - 1);
        cs.count -= 1;
        t.int(@as(i64, e.r) * 1000 + e.g);
        t.mix(e.b);
    }
    t.show();
    t.int(0);
    t.int(0);
    t.int(4);
    t.int(0);
}
