const std = @import("std");
const t = @import("t.zig");
fn E(comptime n: usize) type {
    var f: [n]std.builtin.Type.EnumField = undefined;
    for (0..n) |i| f[i] = .{ .name = std.fmt.comptimePrint("k{d}", .{i}), .value = i };
    return @Type(.{ .@"enum" = .{ .tag_type = u8, .fields = &f, .decls = &.{}, .is_exhaustive = true } });
}
fn all(p: anytype) void {
    t.int(@intCast(p.count()));
    var it = p.iterator();
    while (it.next()) |k| t.mix(@intFromEnum(k));
    t.show();
}
fn b(x: bool) void {
    t.int(@intFromBool(x));
}
fn run(comptime n: usize) void {
    const S = std.EnumSet(E(n));
    const last: E(n) = @enumFromInt(n - 1);
    var a = S.initEmpty();
    all(&a);
    a.remove(last);
    a.insert(last);
    a.insert(last);
    all(&a);
    b(a.contains(last));
    a.toggleAll();
    all(&a);
    var c = S.initFull();
    all(&c);
    b(a.subsetOf(c));
    b(a.supersetOf(c));
    b(a.eql(c));
    a.setPresent(last, true);
    b(a.eql(c));
    c.toggle(last);
    all(&c);
    c.toggleAll();
    all(&c);
    a.setIntersection(c);
    all(&a);
    a.toggleSet(c);
    all(&a);
    a.toggleAll();
    all(&a);
}
pub fn main() void {
    @setEvalBranchQuota(100000);
    t.seed(1);
    run(1);
    run(2);
    run(63);
    run(64);
}
