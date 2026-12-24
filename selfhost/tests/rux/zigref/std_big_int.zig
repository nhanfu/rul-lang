const std = @import("std");
const t = @import("t.zig");
const B = std.math.big.int.Managed;
const a = std.heap.smp_allocator;
fn mb(p: *B, base: u8) void {
    const s = p.toString(a, base, .lower) catch unreachable;
    defer a.free(s);
    t.mixu(s.len);
    for (s) |c| t.mix(c);
}
fn random(p: *B, n: usize) !void {
    try p.set(0);
    for (0..n) |_| {
        try p.shiftLeft(p, 31);
        var d = t.next(2147483648);
        if (@rem(d, 7) == 0) d = 2147483647;
        if (@rem(d, 7) == 1) d = 0;
        try p.addScalar(p, d);
    }
    if (t.next(2) == 1 and !p.eqlZero()) p.negate();
}
fn ord(o: std.math.Order) i64 {
    return switch (o) {
        .lt => -1,
        .eq => 0,
        .gt => 1,
    };
}
fn say(p: *B, base: u8, up: bool) void {
    const s = p.toString(a, base, if (up) .upper else .lower) catch unreachable;
    std.io.getStdOut().writer().print("{s}\n", .{s}) catch unreachable;
}
var buf: std.ArrayList(u8) = undefined;
fn parse(x: *B, kind: u8) !void {
    buf.clearRetainingCapacity();
    for (0..40) |i| {
        if (i == 0) try buf.append('-');
        if (i % 5 == 0) try buf.append('_');
        if (kind == 16) try buf.append(@intCast(65 + i % 6 + 32 * (i % 2))) else try buf.append(@intCast(48 + (i + 1) % kind));
    }
    try x.setString(kind, buf.items);
    t.int(1);
    say(x, 10, false);
    say(x, 16, true);
    say(x, 2, false);
    say(x, 36, false);
}
pub fn main() !void {
    buf = std.ArrayList(u8).init(a);
    t.seed(31);
    var x = try B.init(a);
    var y = try B.init(a);
    var r = try B.init(a);
    var m = try B.init(a);
    for (0..1200) |i| {
        try random(&x, t.nx(20));
        try random(&y, t.nx(12));
        try r.add(&x, &y);
        mb(&r, 16);
        try r.sub(&x, &y);
        mb(&r, 16);
        try r.mul(&x, &y);
        mb(&r, 16);
        t.mix(ord(x.order(y)));
        t.mix(ord(x.orderAbs(y)));
        try r.bitAnd(&x, &y);
        mb(&r, 16);
        try m.bitAnd(&x, &y);
        try r.add(&x, &y);
        try r.sub(&r, &m);
        mb(&r, 16);
        try r.bitXor(&x, &y);
        mb(&r, 16);
        const n = t.nx(200);
        try r.shiftLeft(&x, n);
        mb(&r, 16);
        try r.shiftRight(&x, n);
        mb(&r, 16);
        t.mixu(x.bitCountAbs());
        t.mix(@intFromBool(x.isOdd()));
        if (!y.eqlZero()) {
            try r.divTrunc(&m, &x, &y);
            mb(&r, 10);
            mb(&m, 16);
            try r.divFloor(&m, &x, &y);
            mb(&r, 16);
            mb(&m, 16);
            if (!x.eqlZero()) {
                try r.gcd(&x, &y);
                mb(&r, 16);
            }
        }
        x.abs();
        try r.sqrt(&x);
        mb(&r, 16);
        if (i % 200 == 0) t.show();
    }
    t.show();
    try parse(&x, 10);
    try parse(&x, 16);
    try parse(&x, 3);
    t.int(-2);
    try x.set(1);
    for (1..101) |i| {
        try m.set(i);
        try x.mul(&x, &m);
    }
    say(&x, 10, false);
    try y.sqrt(&x);
    say(&y, 10, false);
    try x.set(-3);
    try y.pow(&x, 201);
    say(&y, 10, false);
    try x.set(std.math.minInt(i64));
    say(&x, 10, false);
    t.int(1);
    t.int(try x.toInt(i64));
    try x.addScalar(&x, -1);
    t.int(if (x.toInt(i64)) |_| 1 else |_| 0);
}
