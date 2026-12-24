const std = @import("std");
const t = @import("t.zig");
pub const panic = std.debug.FullPanic(t.stop);
fn take(o: *?i64) i64 {
    const x = o.*.?;
    o.* = null;
    return x;
}
pub fn main() void {
    var o: ?i64 = 0;
    t.int(take(&o));
    t.int(take(&o));
}
