const std = @import("std");
pub const gpa = std.heap.page_allocator;
pub var s: u64 = 1;
pub var h: u64 = 14695981039346656037;
pub fn seed(n: u64) void {
    s = n;
    h = 14695981039346656037;
}
pub fn next(n: i64) i64 {
    s = s *% 6364136223846793005 +% 1442695040888963407;
    if (n < 1) return 0;
    return @rem(@as(i64, @intCast(s >> 33)), n);
}
pub fn nx(n: usize) usize {
    return @intCast(next(@intCast(n)));
}
pub fn mix(v: i64) void {
    h = (h ^ @as(u64, @bitCast(v))) *% 1099511628211;
}
pub fn mixu(v: usize) void {
    mix(@intCast(v));
}
pub fn int(v: i64) void {
    std.io.getStdOut().writer().print("{d}\n", .{v}) catch unreachable;
}
pub fn show() void {
    int(@bitCast(h));
}
pub fn text(p: []const u8) void {
    std.io.getStdOut().writer().print("{s}\n", .{p}) catch unreachable;
}
pub fn st(r: anyerror!void) void {
    int(if (r) |_| 1 else |_| -1);
}
pub fn opt(v: anytype) void {
    int(if (v) |x| @intCast(x) else -1);
}
pub fn stop(_: []const u8, _: ?usize) noreturn {
    std.process.exit(0);
}
