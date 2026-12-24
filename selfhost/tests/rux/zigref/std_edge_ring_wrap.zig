const std = @import("std");
const t = @import("t.zig");
var rb: std.RingBuffer = undefined;
fn b(x: bool) void {
    t.int(@intFromBool(x));
}
fn show() void {
    t.int(@intCast(rb.len()));
    b(rb.isEmpty());
    b(rb.isFull());
}
fn run(cap: usize) !void {
    rb = try std.RingBuffer.init(t.gpa, cap);
    t.opt(rb.read());
    show();
    for (0..3) |lap| {
        for (0..cap + 1) |i| {
            const got = rb.write(@truncate(lap * 50 + i));
            const bad = if (got) |_| false else |_| true;
            if (bad or i < 3) t.st(got);
        }
        show();
        t.opt(rb.read());
        show();
        rb.writeAssumeCapacity(@intCast(200 + lap));
        show();
        for (0..cap) |_| t.mix(rb.read().?);
        t.show();
        t.opt(rb.read());
        show();
        try rb.write(7);
        t.int(rb.readAssumeLength());
    }
}
pub fn main() !void {
    t.seed(1);
    try run(1);
    try run(4);
    try run(5);
    try run(4096);
}
