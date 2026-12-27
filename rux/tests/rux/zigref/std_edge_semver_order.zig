const std = @import("std");
const t = @import("t.zig");
const V = std.SemanticVersion;
const list = [_][]const u8{
    "1.0.0-alpha",
    "1.0.0-alpha.1",
    "1.0.0-alpha.beta",
    "1.0.0-beta",
    "1.0.0-beta.2",
    "1.0.0-beta.11",
    "1.0.0-rc.1",
    "1.0.0-rc.1+build.9",
    "1.0.0",
    "1.0.0+a",
    "1.0.0+b-1",
    "1.0.0-1",
    "1.0.0-1.2.3",
    "1.0.0-10",
    "1.0.0-2",
    "1.0.0--1",
    "1.0.0-A",
    "1.0.0-a",
    "1.0.0-a-b",
    "1.0.0-0",
    "1.0.0-18446744073709551615",
    "1.0.0-9223372036854775808",
    "0.0.0",
    "18446744073709551615.0.0",
    "9223372036854775807.0.0",
    "1.10.0",
    "1.9.0",
    "1.0.10",
};
fn part(p: ?[]const u8) void {
    t.int(@intFromBool(p != null));
    t.text(p orelse "");
}
pub fn main() !void {
    for (list) |a| {
        const x = try V.parse(a);
        t.int(1);
        std.io.getStdOut().writer().print("{}\n", .{x}) catch unreachable;
        part(x.pre);
        part(x.build);
        for (list) |b| t.int(switch (x.order(try V.parse(b))) {
            .lt => -1,
            .eq => 0,
            .gt => 1,
        });
    }
}
