const std = @import("std");

pub fn main() !void {
    const out = std.io.getStdOut().writer();
    var c: usize = 0;
    while (c < 256) : (c += 1) {
        const b: u8 = @intCast(c);
        const d: u8 = std.fmt.charToDigit(b, 36) catch 99;
        var v: i64 = d;
        v = v * 1000 + std.ascii.toLower(b);
        v = v * 10 + @intFromBool(std.ascii.isDigit(b));
        v = v * 10 + @intFromBool(std.ascii.isAlphabetic(b));
        v = v * 10 + @intFromBool(std.ascii.isAlphanumeric(b));
        try out.print("{d}\n", .{v});
    }
    var x: u6 = 0;
    while (true) : (x += 1) {
        const v = @as(u64, 0x9e3779b97f4a7c15) >> x;
        try out.print("{d}\n", .{@as(i64, 64) - @clz(v)});
        try out.print("{d}\n", .{std.math.rotl(u32, 0x9e3779b9, x & 31)});
        if (x == 63) break;
    }
}
