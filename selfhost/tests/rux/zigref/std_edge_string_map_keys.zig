const std = @import("std");
const t = @import("t.zig");
const keys = [_][]const u8{ "", "a", "ab", "abcdefg", "abcdefgh", "abcdefghi", "abcdefg\x00", "\x00", "\x00\x00", "abcdefghijklmnop", "abcdefghijklmnopq", "A", "a" };
var ms: std.StringArrayHashMap(i64) = undefined;
fn all() void {
    t.int(@intCast(ms.count()));
    for (ms.keys(), ms.values()) |k, v| {
        t.int(@intCast(k.len));
        for (k) |c| t.mix(c);
        t.int(v);
    }
    t.show();
}
fn b(x: bool) void {
    t.int(@intFromBool(x));
}
pub fn main() !void {
    t.seed(1);
    ms = std.StringArrayHashMap(i64).init(t.gpa);
    b(ms.contains(""));
    b(ms.pop() != null);
    b(ms.swapRemove(""));
    for (keys, 0..) |k, i| {
        b(ms.contains(k));
        b(try ms.fetchPut(k, @intCast(i)) != null);
    }
    all();
    b(ms.orderedRemove(keys[0]));
    b(ms.contains(keys[0]));
    b(ms.orderedRemove(keys[8]));
    b(ms.contains(keys[7]));
    b(ms.swapRemove(keys[6]));
    b(ms.contains(keys[3]));
    all();
    t.st(ms.put(keys[0], 99));
    t.st(ms.put(keys[6], 98));
    all();
    const last = ms.pop();
    b(last != null);
    t.int(last.?.value);
    ms.clearRetainingCapacity();
    all();
    b(ms.contains(keys[9]));
    try ms.put(keys[9], 5);
    all();
}
