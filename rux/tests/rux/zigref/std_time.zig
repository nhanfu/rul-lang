const std = @import("std");
const t = @import("t.zig");
const e = std.time.epoch;
fn date(secs: i64) void {
    const s = e.EpochSeconds{ .secs = @intCast(secs) };
    const y = s.getEpochDay().calculateYearDay();
    const m = y.calculateMonthDay();
    const d = s.getDaySeconds();
    t.mix(y.year);
    t.mix(y.day);
    t.mix(m.month.numeric());
    t.mix(m.day_index);
    t.mix(d.getHoursIntoDay());
    t.mix(d.getMinutesIntoHour());
    t.mix(d.getSecondsIntoMinute());
}
fn say(ns: i64) void {
    std.io.getStdOut().writer().print("{}\n", .{std.fmt.fmtDurationSigned(ns)}) catch unreachable;
}
fn inst(s: isize, n: isize) std.time.Instant {
    return .{ .timestamp = .{ .sec = s, .nsec = n } };
}
fn ord(o: std.math.Order) i64 {
    return switch (o) {
        .lt => -1,
        .eq => 0,
        .gt => 1,
    };
}
pub fn main() !void {
    t.seed(32);
    for (0..3000) |i| {
        date(t.next(2147483647) * 4);
        date(@intCast(i * 43200));
    }
    t.show();
    t.int((e.EpochSeconds{ .secs = 1622924906 }).getEpochDay().calculateYearDay().year);
    t.int(@as(i64, @intFromBool(e.isLeapYear(1900))) * 100 + @as(i64, @intFromBool(e.isLeapYear(2000))) * 10 + @intFromBool(e.isLeapYear(2024)));
    t.int(e.getDaysInMonth(.leap, .feb));
    t.int(e.getDaysInMonth(.not_leap, .feb));
    for ([_]i64{ 0, 1, -1, 999, 1000, 1999, 1500000, 1000000000, 61010000000, 3600000000000, 93784005006007, 31536000000000000 + 1000, std.math.maxInt(i64), std.math.minInt(i64) }) |v| say(v);
    for (0..300) |_| {
        const x = t.next(2147483647);
        const s = try std.fmt.allocPrint(std.heap.smp_allocator, "{}", .{std.fmt.fmtDurationSigned(x * t.next(100000))});
        for (s) |c| t.mix(c);
    }
    t.show();
    t.int(5 * std.time.ns_per_s + 5 * std.time.ns_per_ms + 5 * std.time.ns_per_us);
    t.int(@divTrunc(-1999999, std.time.ns_per_ms));
    t.int(@divTrunc(1999999999, std.time.ns_per_s));
    t.int(ord(inst(5, 7).order(inst(5, 9))));
    t.int(ord(inst(6, 7).order(inst(5, 9))));
    t.int(ord(inst(6, 7).order(inst(6, 7))));
    t.int(@intCast(inst(8, 5).since(inst(6, 999999999))));
}
