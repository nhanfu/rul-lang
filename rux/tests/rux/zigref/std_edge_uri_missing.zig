const std = @import("std");
const t = @import("t.zig");
const list = [_][]const u8{
    "a:",
    "a:?",
    "a:#",
    "a:?#",
    "a:b?",
    "a:b#",
    "a:/",
    "a://h",
    "a://h?",
    "a://h#",
    "a://h/?#",
    "a://h?q#f",
    "a://#f",
    "a://?",
    "a:///",
    "a:////x",
    "a://@",
    "a://@h",
    "a://:@h",
    "a://u:@h",
    "a://:p@h",
    "a://u:p@",
    "a://u@:80",
    "a://:80",
    "a://:",
    "a://h:/",
    "a://h:00080/",
    "a://h:1_",
    "a://h:-1",
    "a://h:99999999999999999999",
    "a://[]",
    "a://[]:1",
    "a://[",
    "a://[::1]:",
    "a://[::1]]:5",
    "a://u@[::1]:7/p",
    "a://x]@h",
    "a://a]b",
    "://h",
    ":",
    "a",
    "a b:c",
    "\x00:x",
    "a:\x00b",
    "a?b:c",
    "a:b?c#d?e#f",
    "a://h/%",
    "a://h/%4",
    "a://h/%41%",
    "a://h/%4g%+1%_1%1_%-0%-1",
    "a://h/%%41",
    "a://h/%25%34%31",
};
pub fn main() !void {
    const w = std.io.getStdOut().writer();
    for (list) |s| {
        const u = std.Uri.parse(s) catch |e| {
            t.int(switch (e) {
                error.UnexpectedCharacter => -1,
                error.InvalidFormat => -2,
                error.InvalidPort => -3,
            });
            continue;
        };
        t.int(1);
        const parts = [_]?std.Uri.Component{ .{ .percent_encoded = u.scheme }, u.user, u.password, u.host, u.path, u.query, u.fragment };
        for (parts) |p| {
            t.int(@intFromBool(p != null));
            if (p) |c| try w.print("{s}\n{raw}\n", .{ c.percent_encoded, c });
        }
        t.int(if (u.port) |p| p else -1);
        try w.print("{}\n", .{u});
    }
}
