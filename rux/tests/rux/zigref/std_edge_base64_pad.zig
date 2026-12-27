const std = @import("std");
const t = @import("t.zig");
const c = std.base64.standard;
const list = [_][]const u8{
    "",
    "=",
    "====",
    "AAAA",
    "AA==",
    "AAA=",
    "A===",
    "AB==",
    "AQ==",
    "AAB=",
    "AAE=",
    "AA=A",
    "A=AA",
    "=AAA",
    "AA==AAAA",
    "AAA=AAAA",
    "AAAAAA==",
    "AAAAAAA=",
    "AAAAA===",
    "AAAAA",
    "AAAAAA",
    "AAAAAAA",
    "AAAA====",
    "AA-_",
    "AA+/",
    "/w==",
    "/x==",
    "//8=",
    "//9=",
    "////",
    "AA A",
    "AAAAAAAAAAAAAAAAAAAA",
    "AAAAAAAAAAAAAAAAAAAAAA==",
    "AAAAAAAAAAAA!AAAAAAAAA==",
};
fn finish(b: []const u8) void {
    t.mixu(b.len);
    for (b) |x| t.mix(x);
}
pub fn main() void {
    t.h = 0;
    var out: [64]u8 = undefined;
    for (list) |s| {
        const n = c.Decoder.calcSizeForSlice(s) catch {
            t.mix(-1);
            continue;
        };
        if (c.Decoder.decode(out[0..n], s)) |_| finish(out[0..n]) else |_| t.mix(-1);
    }
    var in: [20]u8 = undefined;
    for (0..20) |i| in[i] = @intCast(255 - i * 13);
    for (0..20) |n| finish(c.Encoder.encode(&out, in[0..n]));
    t.show();
}
