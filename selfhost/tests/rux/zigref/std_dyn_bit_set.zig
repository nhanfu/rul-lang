const std = @import("std");
const t = @import("t.zig");
fn o(x: ?usize) i64 {
    return if (x) |y| @intCast(y) else -1;
}
fn shape(p: *std.DynamicBitSet) void {
    t.mixu(p.capacity());
    t.mixu(p.count());
    t.mix(o(p.findFirstSet()));
    var it = p.iterator(.{});
    while (it.next()) |i| t.mixu(i);
}
pub fn main() !void {
    t.seed(8);
    var a = try std.DynamicBitSet.initEmpty(t.gpa, 0);
    var b = try std.DynamicBitSet.initFull(t.gpa, 0);
    shape(&a);
    var n: usize = 0;
    for (0..1500) |i| {
        const op = t.next(12);
        const at = if (n > 0) t.nx(n) else 0;
        if (op == 0) {
            n = t.nx(3000);
            const fill = t.next(2);
            try a.resize(n, fill == 1);
            try b.resize(n, fill == 0);
        }
        if (op > 0 and op < 4 and n > 0) {
            a.set(at);
            b.toggle(at);
        }
        if (op == 4 and at < n) b.unset(at);
        if (op == 5 and at < n) a.setValue(at, t.next(2) == 1);
        if (op == 6 and at < n) {
            const to = at + t.nx(n - at + 1);
            b.setRangeValue(.{ .start = at, .end = to }, t.next(2) == 1);
        }
        if (op == 7) a.toggleSet(b);
        if (op == 8) b.setIntersection(a);
        if (op == 9) b.setUnion(a);
        if (op == 10) {
            t.mix(o(b.toggleFirstSet()));
            a.toggleAll();
        }
        if (op == 11) {
            t.mix(@intFromBool(a.eql(b)));
            t.mix(@intFromBool(b.unmanaged.subsetOf(a.unmanaged)));
        }
        if (i % 100 == 0) {
            shape(&a);
            shape(&b);
            t.show();
        }
    }
    t.int(0);
}
