const std = @import("std");
const t = @import("t.zig");
pub const panic = std.debug.FullPanic(t.stop);
pub fn main() void {
    var g = std.Random.DefaultPrng.init(1);
    var hi: i64 = 4;
    t.int(g.random().intRangeLessThan(i64, 3, hi));
    hi -= 1;
    t.int(g.random().intRangeLessThan(i64, 3, hi));
}
