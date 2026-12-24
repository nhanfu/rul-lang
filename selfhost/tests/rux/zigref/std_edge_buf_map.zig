const std = @import("std");
const t = @import("t.zig");
var ms: std.BufMap = undefined;
fn show(k: []const u8) void {
    if (ms.get(k)) |v| {
        t.int(1);
        t.text(v);
    } else t.int(0);
    t.int(ms.count());
}
pub fn main() !void {
    ms = std.BufMap.init(t.gpa);
    show("");
    ms.remove("");
    try ms.put("", "empty key");
    show("");
    show("path");
    try ms.put("path", "");
    show("path");
    try ms.put("path", "a value that is much longer than eight bytes");
    show("path!");
    show("path");
    try ms.put("path", "short");
    show("path");
    ms.remove("path");
    ms.remove("path");
    show("path");
    try ms.put("path", "again");
    show("path");
    show("");
    var ss = std.BufSet.init(t.gpa);
    t.int(@intFromBool(ss.contains("")));
    ss.remove("");
    try ss.insert("");
    try ss.insert("");
    t.int(@intCast(ss.count()));
    t.int(@intFromBool(ss.contains("x")));
    try ss.insert("x");
    ss.remove("");
    t.int(@intFromBool(ss.contains("")));
    t.int(@intCast(ss.count()));
    try ss.insert("");
    t.int(@intFromBool(ss.contains("")));
    t.int(@intCast(ss.count()));
}
