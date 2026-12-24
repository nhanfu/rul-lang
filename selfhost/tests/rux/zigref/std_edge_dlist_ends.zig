const std = @import("std");
const t = @import("t.zig");
const L = std.DoublyLinkedList(i64);
var a = L{};
var c = L{};
fn node(v: i64) *L.Node {
    const n = t.gpa.create(L.Node) catch unreachable;
    n.* = .{ .data = v };
    return n;
}
fn all(p: *L) void {
    t.int(@intCast(p.len));
    var n = p.first;
    while (n) |x| : (n = x.next) t.int(x.data);
    n = p.last;
    while (n) |x| : (n = x.prev) t.int(x.data);
}
fn show(n: ?*L.Node) void {
    if (n) |x| {
        t.int(1);
        t.int(x.data);
    } else t.int(0);
}
pub fn main() void {
    show(a.popFirst());
    show(a.pop());
    all(&a);
    a.concatByMoving(&c);
    all(&a);
    const one = node(1);
    a.append(one);
    all(&a);
    a.remove(one);
    t.int(one.data);
    all(&a);
    show(a.popFirst());
    const two = node(2);
    a.prepend(two);
    a.insertBefore(two, node(3));
    a.insertAfter(two, node(4));
    all(&a);
    a.insertBefore(a.first.?, node(5));
    a.insertAfter(a.last.?, node(6));
    all(&a);
    a.remove(a.first.?);
    all(&a);
    a.remove(a.last.?);
    all(&a);
    a.remove(two);
    all(&a);
    c.concatByMoving(&a);
    all(&a);
    all(&c);
    c.concatByMoving(&a);
    all(&c);
    a.append(node(7));
    a.append(node(8));
    a.concatByMoving(&c);
    all(&a);
    all(&c);
    c.append(node(9));
    all(&c);
    show(a.pop());
    show(a.pop());
    show(a.popFirst());
    show(a.popFirst());
    show(a.popFirst());
    show(a.pop());
    all(&a);
    for (0..20) |i| a.prepend(node(@intCast(i)));
    all(&a);
}
