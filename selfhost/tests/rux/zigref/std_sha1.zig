const std = @import("std");
const t = @import("t.zig");
const H = std.crypto.hash.Sha1;
var d: [20]u8 = undefined;
fn show() void {
    std.io.getStdOut().writer().print("{}\n", .{std.fmt.fmtSliceHexLower(&d)}) catch unreachable;
}
var b: [4096]u8 = undefined;
fn rnd(n: usize) []u8 {
    for (b[0..n]) |*x| x.* = @intCast(t.next(256));
    return b[0..n];
}
pub fn main() void {
    t.seed(43);
    H.hash("", &d, .{});
    show();
    H.hash("abc", &d, .{});
    show();
    for (0..200) |n| {
        const s = rnd(n);
        H.hash(s, &d, .{});
        t.mix(d[n % 20]);
        t.mix(d[0]);
        var h = H.init(.{});
        h.update(s);
        const r = rnd(n * 3 % 131);
        h.update(r);
        h.update(r);
        h.final(&d);
        if (n % 20 == 0) show();
    }
    t.show();
    const s = rnd(4096);
    var h = H.init(.{});
    for (0..50) |_| h.update(s);
    h.final(&d);
    show();
}
