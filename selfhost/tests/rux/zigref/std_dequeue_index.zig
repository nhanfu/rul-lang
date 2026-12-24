const std = @import("std");
const t = @import("t.zig");
pub fn main() !void {
    t.seed(25);
    for (0..2000) |_| {
        const n = 5 + t.nx(20);
        var b: [30]i64 = undefined;
        for (0..n) |i| b[i] = t.next(100);
        const old = t.next(100);
        const now = t.next(100);
        const at = std.mem.indexOfScalar(i64, b[0..n], old);
        if (at) |x| b[x] = now;
        t.mix(@intFromBool(at != null));
        _ = t.next(1);
        std.mem.sort(i64, b[0..n], {}, std.sort.asc(i64));
        for (b[0..n]) |v| t.mix(v);
    }
    t.show();
}
