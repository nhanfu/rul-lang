const std = @import("std");
const t = @import("t.zig");
fn run(comptime T: type, p: *std.ArrayList(T)) !void {
    var i: usize = 0;
    while (i < 4000) : (i += 1) {
        const op = t.next(12);
        if (op < 5) {
            try p.append(@truncate(@as(u64, @intCast(t.next(1000000)))));
            t.mix(1);
        } else if (op == 5) {
            const at = t.nx(p.items.len + 1);
            try p.insert(at, @truncate(@as(u64, @intCast(t.next(1000000)))));
            t.mix(1);
        } else if (op == 6 and p.items.len > 0) {
            t.mix(@intCast(p.orderedRemove(t.nx(p.items.len))));
        } else if (op == 7 and p.items.len > 0) {
            t.mix(@intCast(p.swapRemove(t.nx(p.items.len))));
        } else if (op == 8) {
            if (p.pop()) |x| t.mix(@intCast(x)) else t.mix(-1);
        } else if (op == 9) {
            const x: T = @truncate(@as(u64, @intCast(t.next(1000000))));
            try p.appendNTimes(x, t.nx(5));
            t.mix(1);
        } else if (op == 10 and p.items.len > 0) {
            const at = t.nx(p.items.len);
            t.mix(@intCast(p.items[at]));
            p.items[at] = @truncate(@as(u64, @intCast(t.next(1000000))));
            t.mix(@intCast(p.getLast()));
        } else if (op == 11) {
            if (t.next(10) == 0) p.shrinkRetainingCapacity(t.nx(p.items.len + 1));
        }
        t.mixu(p.items.len);
        if (i % 500 == 0) t.show();
    }
    all(T, p);
}
fn all(comptime T: type, p: *std.ArrayList(T)) void {
    for (p.items) |x| t.mix(@intCast(x));
    t.show();
}
pub fn main() !void {
    t.seed(1);
    var xs = std.ArrayList(u64).init(t.gpa);
    var ys = std.ArrayList(u64).init(t.gpa);
    var bs = std.ArrayList(u8).init(t.gpa);
    try run(u64, &xs);
    try run(u8, &bs);
    try ys.append(5);
    try ys.appendSlice(xs.items);
    const n = ys.items.len;
    try ys.ensureTotalCapacity(2 * n);
    ys.appendSliceAssumeCapacity(ys.items[0..n]);
    all(u64, &ys);
    try ys.resize(3);
    all(u64, &ys);
    try ys.appendNTimes(0, 2);
    all(u64, &ys);
    ys.clearRetainingCapacity();
    t.int(@intCast(ys.items.len));
    ys.clearAndFree();
    try ys.append(9);
    all(u64, &ys);
}
