const std = @import("std");
const t = @import("t.zig");
fn R(comptime K: type) type {
    return struct {
        const M = std.AutoHashMap(K, i64);
        fn look(p: *M, k: K) void {
            t.int(@intFromBool(p.contains(k)));
            t.int(p.get(k) orelse -5);
        }
        fn put(p: *M, k: K, v: i64) !void {
            if (try p.fetchPut(k, v)) |e| {
                t.int(1);
                t.int(e.value);
            } else t.int(0);
        }
        fn drop(p: *M, k: K) void {
            if (p.fetchRemove(k)) |e| {
                t.int(1);
                t.int(e.value);
            } else t.int(0);
            t.int(p.count());
        }
        fn first(p: *M) void {
            var it = p.iterator();
            t.int(if (it.next()) |_| 1 else -1);
        }
        fn run(p: *M, k: K) !void {
            look(p, k);
            drop(p, k);
            p.clearRetainingCapacity();
            first(p);
            try put(p, k, 1);
            try put(p, k, 2);
            try put(p, k, 0);
            look(p, k);
            drop(p, k);
            drop(p, k);
            look(p, k);
            first(p);
            try put(p, k, 3);
            look(p, k);
            const g = try p.getOrPut(k);
            t.int(@intFromBool(g.found_existing));
            t.int(g.value_ptr.*);
            g.value_ptr.* = 8;
            look(p, k);
            p.clearRetainingCapacity();
            look(p, k);
            t.int(p.count());
            try put(p, k, 4);
        }
    };
}
pub fn main() !void {
    var ms = std.AutoHashMap(i64, i64).init(t.gpa);
    try R(i64).run(&ms, 0);
    try R(i64).run(&ms, -1);
    try R(i64).run(&ms, std.math.maxInt(i64));
    try R(i64).run(&ms, std.math.minInt(i64));
    t.int(ms.count());
    var bs = std.AutoHashMap(u8, i64).init(t.gpa);
    try R(u8).run(&bs, 0);
    try R(u8).run(&bs, 255);
}
