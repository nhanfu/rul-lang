const std = @import("std");
const t = @import("t.zig");
const Hdr = struct { tag: u8, len: i64, b: u8, c: u8 };
const Rgb = struct { r: u8, g: u8, b: u8 };
var hs = std.ArrayList(Hdr).init(t.gpa);
var cs = std.ArrayList(Rgb).init(t.gpa);
fn b8(x: usize) u8 {
    return @truncate(x);
}
fn hdr(i: usize) Hdr {
    return .{ .tag = b8(i), .len = @intCast(i * 1000000007), .b = b8(i + 1), .c = b8(i + 2) };
}
fn rgb(i: usize) Rgb {
    return .{ .r = b8(i), .g = b8(i * 3), .b = b8(i * 7) };
}
fn mix(a: Hdr, b: Rgb) void {
    t.mix(a.tag);
    t.mix(a.len);
    t.mix(a.b);
    t.mix(a.c);
    t.mix(b.r);
    t.mix(b.g);
    t.mix(b.b);
}
fn all() void {
    for (hs.items, cs.items) |a, b| mix(a, b);
    t.int(@intCast(hs.items.len));
    t.int(@intCast(cs.items.len));
    t.show();
}
pub fn main() !void {
    t.seed(1);
    for (0..100) |i| {
        try hs.append(hdr(i));
        try cs.append(rgb(i));
    }
    all();
    try hs.insert(50, hdr(777));
    try cs.insert(50, rgb(777));
    all();
    mix(hs.orderedRemove(7), cs.orderedRemove(7));
    mix(hs.swapRemove(0), cs.swapRemove(0));
    all();
    hs.items[3] = hdr(5);
    cs.items[3] = rgb(5);
    mix(hs.pop().?, cs.pop().?);
    all();
}
