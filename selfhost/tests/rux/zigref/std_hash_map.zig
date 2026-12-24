const std = @import("std");
const t = @import("t.zig");
fn total(m: anytype) void {
    var sum: i64 = 0;
    var n: usize = 0;
    var it = m.iterator();
    while (it.next()) |e| {
        sum = sum +% @as(i64, @intCast(e.key_ptr.*)) *% 31 +% e.value_ptr.*;
        n += 1;
    }
    t.mix(sum);
    t.mixu(n);
}
fn run(comptime K: type, m: *std.AutoHashMap(K, i64), keys: i64) !void {
    for (0..20000) |i| {
        const op = t.next(10);
        const k: K = if (K == u8) @intCast(t.next(keys)) else t.next(keys) * 1048576 + t.next(3);
        if (op < 4) {
            try m.put(k, t.next(1000000));
            t.mix(1);
        } else if (op == 4) {
            const r = try m.getOrPut(k);
            t.mix(@intFromBool(r.found_existing));
            if (!r.found_existing) r.value_ptr.* = t.next(1000000) else r.value_ptr.* += 1;
        } else if (op == 5 or op == 6 or op == 9) {
            t.mix(@intFromBool(m.remove(k)));
        } else if (op == 7) {
            t.mix(m.get(k) orelse -1);
            t.mix(@intFromBool(m.contains(k)));
            t.mix(m.get(k) orelse 77);
        } else {
            if (m.fetchRemove(k)) |kv| t.mix(kv.value) else t.mix(-1);
        }
        t.mix(m.count());
        if (i % 4000 == 0) {
            total(m);
            t.show();
        }
    }
    total(m);
    t.show();
}
pub fn main() !void {
    t.seed(11);
    var m = std.AutoHashMap(i64, i64).init(t.gpa);
    var b = std.AutoHashMap(u8, i64).init(t.gpa);
    try run(i64, &m, 3000);
    try run(u8, &b, 256);
    m.clearRetainingCapacity();
    total(&m);
    t.int(@intFromBool(m.get(5) != null));
    try m.put(5, 6);
    try m.put(5, 7);
    t.int(m.count());
    t.int(m.get(5) orelse 0);
    const o = try m.fetchPut(5, 8);
    t.int(@intFromBool(o != null));
    t.int(o.?.value);
    t.int(@intFromBool((try m.fetchPut(6, 8)) != null));
    m.clearAndFree();
    t.int(@intFromBool(m.contains(5)));
    try m.put(1, 2);
    total(&m);
    t.show();
}
