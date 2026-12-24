const std = @import("std");
const t = @import("t.zig");
fn all(m: anytype) void {
    for (m.keys(), m.values()) |k, v| {
        t.mix(k);
        t.mix(v);
    }
    t.show();
}
fn step(m: anytype, op: i64, k: anytype) !void {
    if (op < 4) {
        try m.put(k, t.next(1000000));
        t.mix(1);
    }
    if (op == 4) {
        const r = try m.getOrPut(k);
        t.mix(@intFromBool(r.found_existing));
        t.mixu(r.index);
        r.value_ptr.* = t.next(1000000);
    }
    if (op == 5) {
        if (m.fetchSwapRemove(k)) |kv| t.mix(kv.value) else t.mix(-1);
    }
    if (op == 6 and t.next(4) == 0) {
        if (m.fetchOrderedRemove(k)) |kv| t.mix(kv.value) else t.mix(-1);
    }
    if (op == 7) {
        t.mix(if (m.getIndex(k)) |i| @intCast(i) else -1);
        t.mix(@intFromBool(m.contains(k)));
        t.mix(m.get(k) orelse 77);
    }
    if (op == 8) {
        if (m.pop()) |kv| {
            t.mix(kv.key);
            t.mix(kv.value);
        }
    }
    if (op == 9 and m.count() > 0) {
        const at = t.nx(m.count());
        t.mix(m.keys()[at]);
        if (at % 2 == 0) m.swapRemoveAt(at);
    }
    t.mixu(m.count());
}
pub fn main() !void {
    t.seed(12);
    var ms = std.AutoArrayHashMap(i64, i64).init(t.gpa);
    var mb = std.AutoArrayHashMap(u8, i64).init(t.gpa);
    for (0..20000) |i| {
        var op = t.next(12);
        if (op > 9) op = 0;
        try step(&ms, op, t.next(3000) * 65536);
        const op2 = t.next(10);
        try step(&mb, op2, @as(u8, @intCast(t.next(256))));
        if (i % 4000 == 0) {
            all(&ms);
            all(&mb);
        }
    }
    all(&ms);
    all(&mb);
    ms.clearRetainingCapacity();
    t.int(-1);
    try ms.put(9, 1);
    try ms.put(3, 2);
    try ms.put(9, 5);
    all(&ms);
    t.int(0);
    ms.clearAndFree();
    try ms.put(3, 2);
    all(&ms);
}
