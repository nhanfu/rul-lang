const std = @import("std");
const t = @import("t.zig");
const c = std.hash.crc;
const kinds = .{ c.Crc32IsoHdlc, c.Crc32Iscsi, c.Crc32Cksum, c.Crc32Mpeg2, c.Crc64Xz, c.Crc64Ecma182, c.Crc64GoIso, c.Crc64Redis, c.Crc64We, c.Crc64Ms };
var b: [256]u8 = undefined;
fn fill(n: usize, k: usize) []u8 {
    for (b[0..n], 0..) |*x, i| x.* = @truncate(i * 7 + k);
    return b[0..n];
}
fn out(v: anytype) i64 {
    return if (@TypeOf(v) == u32) v else @bitCast(v);
}
pub fn main() void {
    for ([_]usize{ 0, 1, 8, 55, 56, 63, 64, 65, 255 }) |n| {
        inline for (kinds, 0..) |K, k| {
            t.int(out(K.hash(fill(n, k))));
            var h = K.init();
            h.update(fill(n, k));
            h.update("");
            h.update(fill(n, 200));
            t.int(out(h.final()));
        }
    }
}
