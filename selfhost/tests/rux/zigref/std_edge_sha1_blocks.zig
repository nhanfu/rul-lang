const std = @import("std");
const t = @import("t.zig");
const H = std.crypto.hash.Sha1;
var b: [256]u8 = undefined;
var d: [20]u8 = undefined;
fn fill(n: usize, k: usize) []u8 {
    for (b[0..n], 0..) |*x, i| x.* = @truncate(i * 7 + k);
    return b[0..n];
}
fn show() void {
    for (d) |x| t.mix(x);
    t.int(@as(i64, d[0]) * 256 + d[19]);
    t.show();
}
fn run(n: usize) void {
    H.hash(fill(n, 3), &d, .{});
    show();
    var h = H.init(.{});
    h.update(fill(n, 0));
    h.update("");
    h.update(fill(64, 1));
    h.update(fill(n, 2));
    h.final(&d);
    show();
}
pub fn main() void {
    t.seed(1);
    for ([_]usize{ 0, 1, 2, 3, 4, 54, 55, 56, 57, 62, 63, 64, 65, 111, 112, 119, 120, 121, 127, 128, 129, 183, 184, 191, 192, 193 }) |n| run(n);
    var h = H.init(.{});
    h.final(&d);
    show();
}
