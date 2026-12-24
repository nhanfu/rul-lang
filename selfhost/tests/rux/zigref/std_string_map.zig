const std = @import("std");
const t = @import("t.zig");
var ms = std.StringArrayHashMap(i64).init(t.gpa);
fn name(n: usize) ![]const u8 {
    var b = std.ArrayList(u8).init(t.gpa);
    for (0..n % 23) |i| try b.append(@intCast(97 + (n + i) % 26));
    try b.writer().print("{d}", .{n});
    return b.items;
}
fn all() void {
    for (ms.keys(), ms.values()) |k, v| {
        t.mixu(k.len);
        for (k) |c| t.mix(c);
        t.mix(v);
    }
    t.show();
}
var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
pub fn main() !void {
    t.seed(13);
    var names: [700][]const u8 = undefined;
    for (0..700) |i| names[i] = try name(i);
    for (0..12000) |i| {
        const op = t.next(9);
        const key = names[t.nx(700)];
        if (op < 3) {
            try ms.put(key, t.next(1000000));
            t.mix(1);
        }
        if (op == 3) {
            t.mix(ms.get(key) orelse -1);
            t.mix(@intFromBool(ms.contains(key)));
            t.mix(if (ms.getIndex(key)) |x| @intCast(x) else -1);
        }
        if (op == 4) t.mix(if (ms.fetchSwapRemove(key)) |kv| kv.value else -1);
        if (op == 5) t.mix(if (ms.fetchOrderedRemove(key)) |kv| kv.value else -1);
        if (op == 6) {
            const r = try ms.getOrPut(key);
            t.mix(@intFromBool(r.found_existing));
            t.mixu(r.index);
            r.value_ptr.* = @intCast(i);
        }
        if (op == 7 and t.next(4) == 0) t.mix(if (ms.pop()) |kv| kv.value else -1);
        t.mixu(ms.count());
        if (i % 2000 == 0) all();
    }
    all();
    try ms.put("", 5);
    t.int(1);
    t.int(ms.get("").?);
    ms.clearAndFree();
    t.int(0);
    t.int(0);
    try ms.put("", 6);
    all();
}
