const std = @import("std");
const t = @import("t.zig");
fn all(p: anytype) void {
    t.int(@intCast(p.count()));
    t.opt(p.findFirstSet());
    var it = p.iterator(.{});
    while (it.next()) |x| t.mixu(x);
    t.show();
}
fn b(x: bool) void {
    t.int(@intFromBool(x));
}
fn run(comptime n: usize) void {
    const S = std.StaticBitSet(n);
    const last = n - 1;
    var a = S.initEmpty();
    all(&a);
    t.opt(a.toggleFirstSet());
    a.set(last);
    all(&a);
    b(a.isSet(last));
    a.toggleAll();
    all(&a);
    b(a.isSet(last));
    a.toggle(last);
    all(&a);
    a.unset(last);
    all(&a);
    var c = S.initFull();
    all(&c);
    b(a.subsetOf(c));
    b(a.supersetOf(c));
    a.setValue(last, true);
    b(a.eql(c));
    t.opt(a.toggleFirstSet());
    b(a.eql(c));
    c.toggleAll();
    all(&c);
    c.setUnion(a);
    all(&c);
    c.toggleSet(a);
    all(&c);
}
pub fn main() void {
    t.seed(1);
    run(1);
    run(63);
    run(64);
    run(65);
    run(127);
    run(128);
    run(129);
    run(16383);
    run(16384);
}
