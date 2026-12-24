const std = @import("std");
const t = @import("t.zig");
fn cast(comptime T: type, v: i64) T {
    return if (T == u8) @truncate(@as(u64, @bitCast(v))) else v;
}
fn fill(comptime T: type, p: *std.ArrayList(T), n: usize, kind: usize) !void {
    p.clearRetainingCapacity();
    const m: i64 = @intCast(n);
    for (0..n) |j| {
        const i: i64 = @intCast(j);
        var v = t.next(1000000) - 500000;
        switch (kind) {
            1 => v = i,
            2 => v = m - i,
            3 => v = 7,
            4 => v = t.next(4),
            5 => v = if (m < 2 * i) m - i else i,
            6 => {
                v = i;
                if (t.next(50) == 0) v = t.next(m);
            },
            else => {},
        }
        try p.append(cast(T, v));
    }
}
fn all(comptime T: type, p: *std.ArrayList(T)) void {
    for (p.items) |x| t.mix(x);
}
fn check(comptime T: type, p: *std.ArrayList(T)) void {
    t.mix(@intFromBool(std.sort.isSorted(T, p.items, {}, std.sort.asc(T))));
    all(T, p);
}
fn o(x: ?usize) i64 {
    return if (x) |y| @intCast(y) else -1;
}
fn cmp(comptime T: type) fn (T, T) std.math.Order {
    return struct {
        fn f(a: T, b: T) std.math.Order {
            return std.math.order(a, b);
        }
    }.f;
}
fn search(comptime T: type, p: *std.ArrayList(T)) void {
    for (0..20) |_| {
        const x = cast(T, t.next(300));
        t.mixu(std.sort.lowerBound(T, p.items, x, cmp(T)));
        t.mixu(std.sort.upperBound(T, p.items, x, cmp(T)));
        if (std.sort.binarySearch(T, p.items, x, cmp(T))) |at| {
            t.mix(p.items[at]);
            t.mix(1);
        } else t.mix(0);
    }
}
fn run(comptime T: type, p: *std.ArrayList(T), n: usize) !void {
    const lt = std.sort.asc(T);
    for (0..7) |kind| {
        try fill(T, p, n, kind);
        t.mix(o(std.sort.argMin(T, p.items, {}, lt)));
        t.mix(o(std.sort.argMax(T, p.items, {}, lt)));
        t.mix(@intFromBool(std.sort.isSorted(T, p.items, {}, lt)));
        std.sort.pdq(T, p.items, {}, lt);
        check(T, p);
        search(T, p);
        try fill(T, p, n, kind);
        std.sort.heap(T, p.items, {}, lt);
        check(T, p);
        if (n < 400) {
            try fill(T, p, n, kind);
            std.sort.insertion(T, p.items, {}, lt);
            check(T, p);
        }
        try fill(T, p, n, kind);
        std.sort.pdq(T, p.items[n / 4 .. n / 2], {}, lt);
        all(T, p);
    }
    t.show();
}
pub fn main() !void {
    t.seed(9);
    var xs = std.ArrayList(i64).init(t.gpa);
    var bs = std.ArrayList(u8).init(t.gpa);
    for ([_]usize{ 0, 1, 2, 3, 20, 21, 150, 5000 }) |n| try run(i64, &xs, n);
    try run(u8, &bs, 200);
    try run(u8, &bs, 3000);
}
