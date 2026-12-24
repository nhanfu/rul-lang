const std = @import("std");
const t = @import("t.zig");
const L = std.SinglyLinkedList(i64);
var a = L{};
fn node(v: i64) *L.Node {
    const n = t.gpa.create(L.Node) catch unreachable;
    n.* = .{ .data = v };
    return n;
}
fn all() void {
    t.int(@intCast(a.len()));
    var n = a.first;
    while (n) |x| : (n = x.next) t.int(x.data);
}
fn show(n: ?*L.Node) void {
    if (n) |x| {
        t.int(1);
        t.int(x.data);
    } else t.int(0);
}
pub fn main() void {
    show(a.popFirst());
    L.Node.reverse(&a.first);
    all();
    const one = node(1);
    a.prepend(one);
    show(one.removeNext());
    L.Node.reverse(&a.first);
    all();
    t.int(a.first.?.findLast().data);
    a.remove(one);
    t.int(one.data);
    all();
    show(a.popFirst());
    const two = node(2);
    a.prepend(two);
    const tail = node(3);
    two.insertAfter(tail);
    tail.insertAfter(node(4));
    const head = node(5);
    a.prepend(head);
    all();
    t.int(a.first.?.findLast().data);
    L.Node.reverse(&a.first);
    all();
    a.remove(head);
    t.int(head.data);
    all();
    a.remove(a.first.?);
    all();
    show(tail.removeNext());
    show(tail.removeNext());
    all();
    for (0..20) |i| tail.insertAfter(node(@intCast(i)));
    all();
    while (a.first != null) show(a.popFirst());
    show(a.popFirst());
}
