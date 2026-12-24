const std = @import("std");
const t = @import("t.zig");
var g = std.Random.DefaultPrng.init(77);
fn s(v: u64) void {
    t.int(@bitCast(v));
}
fn listOf(n: usize) void {
    var b: [100]i64 = undefined;
    for (0..n) |i| b[i] = @intCast(i);
    g.random().shuffle(i64, b[0..n]);
    for (b[0..n]) |x| t.int(x);
    s(g.next());
}
fn some(n: usize) void {
    var b: [100]u8 = undefined;
    g.random().bytes(b[0..n]);
    t.int(@intCast(n));
    for (b[0..n]) |x| t.int(x);
    s(g.next());
}
pub fn main() void {
    const top = std.math.maxInt(i64);
    const low = std.math.minInt(i64);
    const max = std.math.maxInt(u64);
    const r = g.random();
    for (0..20) |_| {
        s(r.uintLessThan(u64, 1));
        s(r.uintLessThan(u64, 2));
        s(r.uintLessThan(u64, max));
        s(r.uintLessThan(u64, 1 << 63));
        s(r.uintLessThan(u64, (1 << 63) + 1));
        s(r.uintLessThanBiased(u64, 1));
        s(r.uintLessThanBiased(u64, max));
        s(r.uintAtMost(u64, 0));
        s(r.uintAtMost(u64, max));
        s(r.uintAtMost(u64, max - 1));
        t.int(r.intRangeLessThan(i64, 5, 6));
        t.int(r.intRangeLessThan(i64, low, top));
        t.int(r.intRangeLessThan(i64, -1, 0));
        t.int(r.intRangeAtMost(i64, 5, 5));
        t.int(r.intRangeAtMost(i64, low, low));
        t.int(r.intRangeAtMost(i64, top, top));
        t.int(r.intRangeAtMost(i64, low, top));
        t.int(@intFromBool(r.boolean()));
        s(r.int(u64));
        t.int(r.int(u7));
    }
    listOf(0);
    listOf(1);
    listOf(2);
    listOf(9);
    some(0);
    some(1);
    some(7);
    some(8);
    some(9);
}
