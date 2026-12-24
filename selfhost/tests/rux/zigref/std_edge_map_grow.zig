const std = @import("std");
const t = @import("t.zig");
fn sum(p: anytype) void {
    var s: i64 = 0;
    var n: i64 = 0;
    var it = p.iterator();
    while (it.next()) |e| {
        s += @as(i64, e.key_ptr.*) * 31 + e.value_ptr.*;
        n += 1;
    }
    t.int(n);
    t.int(s);
}
pub fn main() !void {
    t.h = 0;
    var ms = std.AutoHashMap(i64, i64).init(t.gpa);
    for (0..100) |n| {
        const i: i64 = @intCast(n);
        try ms.put(i, i * i);
        t.mix(1);
        t.mix(ms.count());
        for (0..n + 1) |j| t.mix(ms.get(@intCast(j)) orelse -1);
        t.mix(ms.get(i + 1) orelse -1);
    }
    t.show();
    sum(&ms);
    for (0..100) |n| if (n % 3 != 0) t.mix(@intFromBool(ms.remove(@intCast(n))));
    sum(&ms);
    for (0..3000) |n| {
        const k: i64 = @intCast(1000 + n);
        try ms.put(k, @intCast(n));
        t.mix(@intFromBool(ms.remove(k)));
        t.mix(@intFromBool(ms.contains(k)));
    }
    t.show();
    sum(&ms);
    var bs = std.AutoHashMap(u8, i64).init(t.gpa);
    for (0..256) |n| try bs.put(@intCast(n), @intCast(n));
    t.int(bs.count());
    sum(&bs);
}
