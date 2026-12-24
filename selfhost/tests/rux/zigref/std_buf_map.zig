const std = @import("std");
const t = @import("t.zig");
fn fill(b: *std.ArrayList(u8), n: usize, m: usize) !void {
    b.clearRetainingCapacity();
    for (0..m) |i| try b.append(@intCast(65 + (n + i) % 26));
    try b.writer().print("{d}", .{n});
}
pub fn main() !void {
    t.seed(14);
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    const a = gpa.allocator();
    var env = std.BufMap.init(a);
    var set = std.BufSet.init(a);
    var key = std.ArrayList(u8).init(a);
    var val = std.ArrayList(u8).init(a);
    for (0..6000) |i| {
        const op = t.next(6);
        const n = t.nx(200);
        try fill(&key, n, n % 9);
        if (op < 2) {
            const v = t.nx(1000);
            try fill(&val, v, v % 40);
            try env.put(key.items, val.items);
            t.mix(1);
            try set.insert(key.items);
            t.mix(1);
        }
        if (op == 2 or op == 3) {
            if (env.get(key.items)) |v| {
                t.mixu(v.len);
                for (v) |c| t.mix(c);
            } else t.mix(-1);
            t.mix(@intFromBool(set.contains(key.items)));
        }
        if (op == 4) env.remove(key.items);
        if (op == 5) set.remove(key.items);
        t.mix(env.count());
        t.mixu(set.count());
        if (i % 1000 == 0) t.show();
    }
    t.show();
    t.int(0);
}
