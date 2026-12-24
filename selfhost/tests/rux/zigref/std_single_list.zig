const std = @import("std");
const t = @import("t.zig");
const L = std.SinglyLinkedList(i64);
var s = L{};
fn walk() void {
    var at = s.first;
    while (at) |n| : (at = n.next) t.mix(n.data);
    t.mixu(s.len());
}
fn pick(k: usize) *L.Node {
    var at = s.first.?;
    for (0..k) |_| at = at.next.?;
    return at;
}
fn node(v: usize) *L.Node {
    const n = std.heap.smp_allocator.create(L.Node) catch unreachable;
    n.* = .{ .data = @intCast(v) };
    return n;
}
pub fn main() void {
    t.seed(22);
    for (0..6000) |i| {
        const op = t.next(8);
        const n = s.len();
        if (op < 2) s.prepend(node(i));
        if (op == 2 or op == 3) {
            const k = t.nx(n);
            if (n > 0) pick(k).insertAfter(node(i));
        }
        if (op == 4) if (s.popFirst()) |x| t.mix(x.data);
        if (op == 5) {
            const k = t.nx(n);
            if (n > 0) t.mix(if (pick(k).removeNext()) |x| x.data else -1);
        }
        if (op == 6) {
            const k = t.nx(n);
            if (n > 0) {
                const x = pick(k);
                s.remove(x);
                t.mix(x.data);
            }
        }
        if (op == 7) {
            if (t.next(20) == 0) {
                L.Node.reverse(&s.first);
                if (n > 0) t.mix(s.first.?.findLast().data);
            }
        }
        if (i % 50 == 0) walk();
        if (i % 1000 == 0) t.show();
    }
    walk();
    t.show();
}
