const std = @import("std");
const t = @import("t.zig");
const e = std.time.epoch;
fn show(secs: u64) void {
    const s = e.EpochSeconds{ .secs = secs };
    const y = s.getEpochDay().calculateYearDay();
    const m = y.calculateMonthDay();
    const d = s.getDaySeconds();
    t.int(s.getEpochDay().day);
    t.int(y.year);
    t.int(y.day);
    t.int(m.month.numeric());
    t.int(m.day_index);
    t.int(d.getHoursIntoDay());
    t.int(d.getMinutesIntoHour());
    t.int(d.getSecondsIntoMinute());
}
pub fn main() void {
    show(0);
    show(86399);
    show(86400);
    show(31535999);
    show(31536000);
    show(68169599);
    show(68169600);
    show(68255999);
    show(68256000);
    show(951782399);
    show(951782400);
    show(951868799);
    show(951868800);
    show(978307199);
    show(978307200);
    show(4107542399);
    show(4107542400);
    show(4107628800);
    show(1709164800);
    show(1709251199);
    show(1709251200);
    show(1735689599);
    show(1735689600);
    show(2147483647);
    show(2147483648);
    show(4294967295);
    show(4294967296);
    show(2005949145599);
}
