const std = @import("std");
const t = @import("t.zig");
pub const panic = std.debug.FullPanic(t.stop);
fn year(secs: u64) void {
    t.int((std.time.epoch.EpochSeconds{ .secs = secs }).getEpochDay().calculateYearDay().year);
}
pub fn main() void {
    year(2005949145599);
    year(2005949145600);
}
