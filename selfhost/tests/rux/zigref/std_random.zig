const std = @import("std");
const t = @import("t.zig");
fn s(v: u64) i64 {
    return @bitCast(v);
}
pub fn main() void {
    var g = std.Random.DefaultPrng.init(0);
    t.int(s(g.next()));
    t.int(s(g.next()));
    g = std.Random.DefaultPrng.init(std.math.maxInt(u64));
    t.int(s(g.next()));
    g.jump();
    t.int(s(g.next()));
    const r = g.random();
    for (0..5000) |i| {
        t.mix(s(r.int(u64)));
        t.mix(@intFromBool(r.boolean()));
        t.mix(r.int(u32));
        t.mix(s(r.uintLessThan(u64, i + 1)));
        t.mix(s(r.uintLessThan(u64, std.math.maxInt(u64) - i)));
        t.mix(s(r.uintLessThan(u64, (1 << 63) + i)));
        t.mix(s(r.uintAtMost(u64, i)));
        t.mix(s(r.uintAtMost(u64, std.math.maxInt(u64))));
        t.mix(r.intRangeLessThan(i64, -50, @intCast(i)));
        t.mix(r.intRangeAtMost(i64, std.math.minInt(i64), std.math.maxInt(i64)));
        t.mix(s(r.uintLessThanBiased(u64, i * 1000 + 1)));
        t.mix(@intFromFloat(r.float(f64) * 9007199254740992.0));
        if (i % 1000 == 0) t.show();
    }
    t.show();
    var b: [1003]u8 = undefined;
    r.bytes(&b);
    t.int(1003);
    for (b) |x| t.mix(x);
    t.show();
    var d: [500]i64 = undefined;
    for (0..500) |i| d[i] = @intCast(i);
    r.shuffle(i64, &d);
    for (d) |x| t.mix(x);
    t.show();
}
