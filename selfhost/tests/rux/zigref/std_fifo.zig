const std = @import("std");
const t = @import("t.zig");
fn v(comptime T: type) T {
    return @truncate(@as(u64, @intCast(t.next(1000000))));
}
fn run(comptime T: type, comptime N: usize) void {
    var p = std.fifo.LinearFifo(T, .{ .Static = N }).init();
    var i: usize = 0;
    while (i < 5000) : (i += 1) {
        const op = t.next(9);
        if (op < 4) {
            if (p.writeItem(v(T))) |_| t.mix(1) else |_| t.mix(-1);
        } else if (op == 4) {
            if (p.unget(&[_]T{v(T)})) |_| t.mix(1) else |_| t.mix(-1);
        } else if (op < 7) {
            if (p.readItem()) |x| t.mix(@intCast(x)) else t.mix(-1);
        } else if (op == 7) {
            if (p.count > 0) t.mix(@intCast(p.peekItem(t.nx(p.count))));
        } else {
            const n = t.nx(4);
            if (n <= p.count) p.discard(n);
        }
        t.mixu(p.readableLength());
        t.mixu(p.writableLength());
        if (i % 1000 == 0) t.show();
    }
    t.show();
}
pub fn main() !void {
    t.seed(4);
    run(u64, 32);
    run(u8, 256);
    var rb = try std.RingBuffer.init(t.gpa, 13);
    var i: usize = 0;
    while (i < 5000) : (i += 1) {
        const op = t.next(9);
        if (op < 4) {
            if (rb.write(@intCast(t.next(256)))) |_| t.mix(1) else |_| t.mix(-1);
        } else if (op == 4) {
            rb.writeAssumeCapacity(@intCast(t.next(256)));
        } else {
            if (rb.read()) |x| t.mix(x) else t.mix(-1);
        }
        t.mixu(rb.len());
        t.mix(@intFromBool(rb.isEmpty()));
        t.mix(@intFromBool(rb.isFull()));
        t.mixu(rb.read_index);
        t.mixu(rb.write_index);
        if (i % 1000 == 0) t.show();
    }
    t.show();
}
