const std = @import("std");
const t = @import("t.zig");
fn o(x: ?usize) i64 {
    return if (x) |y| @intCast(y) else -1;
}
fn shape(p: anytype) void {
    t.mixu(p.count());
    t.mix(o(p.findFirstSet()));
    var it = p.iterator(.{});
    while (it.next()) |i| t.mixu(i);
}
fn b(x: bool) i64 {
    return @intFromBool(x);
}
fn run(comptime n: usize) void {
    const S = std.StaticBitSet(n);
    var x = S.initEmpty();
    var y = S.initFull();
    shape(x);
    shape(y);
    for (0..600) |i| {
        const op = t.next(14);
        const at = t.nx(n);
        switch (op) {
            0...3 => x.set(at),
            4 => x.unset(at),
            5 => y.toggle(at),
            6 => y.setValue(at, t.next(2) == 1),
            7 => {
                const to = at + t.nx(n - at + 1);
                y.setRangeValue(.{ .start = at, .end = to }, t.next(2) == 1);
            },
            8 => x.toggleSet(y),
            9 => x.toggleAll(),
            10 => y.setIntersection(x),
            11 => y.setUnion(x),
            12 => t.mix(o(y.toggleFirstSet())),
            else => {
                t.mix(b(y.subsetOf(x)));
                t.mix(b(y.supersetOf(x)));
                t.mix(b(x.eql(y)));
            },
        }
        t.mix(b(x.isSet(at)));
        t.mix(b(y.isSet(at)));
        if (i % 100 == 0) {
            shape(x);
            shape(y);
            t.show();
        }
    }
    shape(x);
    shape(y);
    t.show();
    x = S.initFull();
    shape(x);
    y = S.initEmpty();
    shape(y);
    t.int(b(y.subsetOf(x)));
    t.int(b(x.eql(y)));
    t.show();
}
pub fn main() void {
    t.seed(6);
    run(10);
    run(64);
    run(200);
    run(1000);
}
