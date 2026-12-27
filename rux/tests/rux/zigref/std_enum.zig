const std = @import("std");
const t = @import("t.zig");
const Color = enum { red, green, blue, black };
const Rgb = struct { r: u8 = 0, g: u8 = 0, b: u8 = 0 };
fn shape(p: std.EnumSet(Color)) void {
    t.int(@intCast(p.count()));
    var it = p.iterator();
    while (it.next()) |k| t.int(@intFromEnum(k));
}
fn b(x: bool) void {
    t.int(@intFromBool(x));
}
pub fn main() void {
    var w = std.EnumArray(Color, i64).initFill(7);
    w.set(.blue, -3);
    t.int(w.get(.red) + w.get(.blue));
    var l = std.EnumArray(Color, u8).initFill(2);
    l.set(.black, 255);
    t.int(@as(i64, l.get(.black)) + l.get(.green));
    var s = std.EnumArray(Color, Rgb).initFill(.{});
    s.getPtr(.green).g = 200;
    t.int(@as(i64, s.get(.green).g) + s.get(.red).g);
    var seen = std.EnumSet(Color).initEmpty();
    var other = std.EnumSet(Color).initFull();
    seen.insert(.green);
    seen.insert(.black);
    shape(seen);
    shape(other);
    b(seen.contains(.red));
    b(seen.subsetOf(other));
    b(seen.supersetOf(other));
    seen.remove(.green);
    seen.toggle(.blue);
    seen.setPresent(.red, true);
    shape(seen);
    seen.toggleAll();
    shape(seen);
    seen.setUnion(other);
    b(seen.eql(other));
    other.remove(.red);
    seen.setIntersection(other);
    shape(seen);
    seen.toggleSet(other);
    shape(seen);
    var m = std.EnumMap(Color, i64){};
    b(m.contains(.red));
    m.put(.red, 5);
    m.put(.black, 9);
    t.int(@intCast(m.count()));
    b(m.get(.black) != null);
    t.int(m.get(.black).?);
    m.remove(.black);
    b(m.get(.black) != null);
    t.int(@intCast(m.count()));
}
