const std = @import("std");
const t = @import("t.zig");
const R = struct { x: i64, y: i64, z: i64 };
var m = std.MultiArrayList(R){};
fn all() void {
    for (0..m.len) |i| {
        t.mix(m.items(.x)[i]);
        t.mix(m.items(.y)[i]);
        t.mix(m.items(.z)[i]);
    }
    t.show();
}
const X = struct {
    pub fn lessThan(_: X, a: usize, b: usize) bool {
        return m.items(.x)[a] < m.items(.x)[b];
    }
};
const Y = struct {
    pub fn lessThan(_: Y, a: usize, b: usize) bool {
        return m.items(.y)[a] < m.items(.y)[b];
    }
};
pub fn main() !void {
    t.seed(26);
    const a = std.heap.smp_allocator;
    for (0..9000) |iu| {
        const i: i64 = @intCast(iu);
        const op = t.next(9);
        const k = t.next(50);
        const at = t.nx(m.len);
        const r = R{ .x = k, .y = i, .z = k * i };
        if (op < 4) try m.append(a, r);
        if (op == 4) try m.insert(a, at, r);
        if (m.len > 0) {
            if (op == 5) m.swapRemove(at);
            if (op == 6) m.orderedRemove(at);
            if (op == 7) m.set(at, r);
            if (op == 8) {
                const g = m.get(at);
                t.mix(g.x + g.y + g.z);
            }
        }
        if (iu % 100 == 0) if (m.pop()) |g| t.mix(g.y);
        t.mixu(m.len);
        if (iu % 1500 == 0) {
            m.sort(X{});
            all();
        }
    }
    all();
    m.sort(X{});
    all();
    m.sort(Y{});
    all();
    m.items(.z)[0] = 77;
    t.int(m.items(.z)[0]);
    m.shrinkRetainingCapacity(5);
    t.int(5);
    all();
    m.clearRetainingCapacity();
    t.int(0);
}
