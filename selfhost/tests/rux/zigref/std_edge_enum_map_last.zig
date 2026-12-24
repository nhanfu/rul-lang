const std = @import("std");
const t = @import("t.zig");
fn E(comptime n: usize) type {
    var f: [n]std.builtin.Type.EnumField = undefined;
    for (0..n) |i| f[i] = .{ .name = std.fmt.comptimePrint("k{d}", .{i}), .value = i };
    return @Type(.{ .@"enum" = .{ .tag_type = u8, .fields = &f, .decls = &.{}, .is_exhaustive = true } });
}
fn look(m: anytype, k: anytype) void {
    t.int(@intFromBool(m.contains(k)));
    if (m.get(k)) |v| {
        t.int(1);
        t.int(v);
    } else t.int(0);
    t.int(@intCast(m.count()));
}
fn run(comptime n: usize) void {
    const last: E(n) = @enumFromInt(n - 1);
    var m = std.EnumMap(E(n), i64){};
    look(&m, last);
    m.remove(last);
    m.put(last, 0);
    look(&m, last);
    m.put(last, -4);
    look(&m, last);
    m.put(.k0, 6);
    look(&m, .k0);
    look(&m, last);
    m.remove(last);
    m.remove(last);
    look(&m, last);
    m.put(last, 12);
    look(&m, last);
    var w = std.EnumArray(E(n), i64).initFill(3);
    w.set(last, 9);
    t.int(w.get(.k0));
    t.int(w.get(last));
}
pub fn main() void {
    @setEvalBranchQuota(100000);
    run(1);
    run(2);
    run(63);
    run(64);
}
