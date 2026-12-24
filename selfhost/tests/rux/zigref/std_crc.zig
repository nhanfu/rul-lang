const std = @import("std");
const t = @import("t.zig");
const c = std.hash.crc;
const kinds = .{ c.Crc32IsoHdlc, c.Crc32Iscsi, c.Crc32Cksum, c.Crc32Mpeg2, c.Crc64Xz, c.Crc64Ecma182, c.Crc64GoIso, c.Crc64Redis, c.Crc64We, c.Crc64Ms };
fn out(v: anytype) i64 {
    return if (@TypeOf(v) == u32) v else @bitCast(v);
}
pub fn main() void {
    t.seed(42);
    inline for (kinds) |K| t.int(out(K.hash("123456789")));
    t.int(out(c.Crc32.hash("123456789")));
    t.int(out(c.Crc64Xz.hash("123456789")));
    var b: [400]u8 = undefined;
    inline for (kinds) |K| {
        for (0..40) |n| {
            const s = b[0 .. n * 7];
            for (s) |*x| x.* = @intCast(t.next(256));
            t.mix(out(K.hash(s)));
            var h = K.init();
            h.update(s);
            h.update(s);
            t.mix(out(h.final()));
        }
        t.show();
    }
}
