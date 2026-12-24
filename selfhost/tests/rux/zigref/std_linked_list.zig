const std = @import("std");
const t = @import("t.zig");
const L = std.DoublyLinkedList(i64);
fn walk(p: *L) void {
    var at = p.first;
    while (at) |n| : (at = n.next) t.mix(n.data);
    at = p.last;
    while (at) |n| : (at = n.prev) t.mix(n.data);
    t.mixu(p.len);
}
pub fn main() void {
    t.seed(21);
    var nodes: [512]L.Node = undefined;
    var in = [_]bool{false} ** 512;
    for (0..512) |i| nodes[i] = .{ .data = @intCast(i) };
    var left = L{};
    var right = L{};
    for (0..8000) |i| {
        const op = t.next(7);
        const v = t.nx(512);
        const o = t.nx(512);
        if (!in[v]) {
            if (op == 0) {
                left.append(&nodes[v]);
                in[v] = true;
            }
            if (op == 1) {
                left.prepend(&nodes[v]);
                in[v] = true;
            }
            if (in[o]) {
                if (op == 2) {
                    left.insertAfter(&nodes[o], &nodes[v]);
                    in[v] = true;
                }
                if (op == 3) {
                    left.insertBefore(&nodes[o], &nodes[v]);
                    in[v] = true;
                }
            }
        } else if (op == 4) {
            left.remove(&nodes[v]);
            t.mixu(v);
            in[v] = false;
        }
        if (op == 5) if (left.pop()) |n| {
            t.mix(n.data);
            in[@intCast(n.data)] = false;
        };
        if (op == 6) if (left.popFirst()) |n| {
            t.mix(n.data);
            in[@intCast(n.data)] = false;
        };
        if (i % 100 == 0) walk(&left);
        if (i % 1000 == 0) t.show();
    }
    walk(&left);
    t.show();
    var a = L.Node{ .data = 1000 };
    var b = L.Node{ .data = 1001 };
    right.append(&a);
    right.append(&b);
    left.concatByMoving(&right);
    walk(&left);
    walk(&right);
    t.show();
    right.concatByMoving(&left);
    walk(&left);
    walk(&right);
    t.show();
    t.int(@intFromBool(left.pop() != null));
    t.int(100);
    t.int(200);
    t.int(-1);
}
