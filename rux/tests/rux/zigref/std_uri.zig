const std = @import("std");
const t = @import("t.zig");
const list = [_][]const u8{
    "https://example.com/",
    "http://user:pass@example.com:8080/a/b?x=1&y=2#frag",
    "ftp://ftp.is.co.za/rfc/rfc1808.txt",
    "ldap://[2001:db8::7]/c=GB?objectClass?one",
    "mailto:John.Doe@example.com",
    "news:comp.infosystems.www.servers.unix",
    "tel:+1-816-555-1212",
    "telnet://192.0.2.16:80/",
    "urn:oasis:names:specification:docbook:dtd:xml:4.1.2",
    "file:///an/absolute/path",
    "file:/an/absolute/path",
    "http://user@host",
    "http://user:@host",
    "http://:pw@host",
    "http://host:0",
    "http://host:65535/",
    "http://host:65536/",
    "http://host:",
    "http://host:8_0/",
    "http://host:+80/",
    "http://host:-0/",
    "http://host:-5/",
    "http://host:_80/",
    "http://",
    "http://?q",
    "http:///p",
    "a:b",
    "a:",
    ":",
    "noscheme",
    "no/scheme:x",
    "http://u@",
    "http://u@/x",
    "http://]x",
    "http://[::1",
    "http://[::1]:99/z",
    "http://[::1]x:99/z",
    "http://[::1]/z",
    "http://a@b@c/",
    "http://h/%20a%2Fb%zz%4",
    "http://h/%+5x%41",
    "http://h?a=%20#%41",
    "http://h#only",
    "http://h/p?#x",
    "http://h/p?q?",
    "x+y-z.1://h",
    "git+ssh://h:22/r.git",
    "http://a:b:c@h:1:2/",
    "http://h:12a/",
    "HTTP://UPPER.Example/%c3%A9",
    "",
    "http://a b/c d",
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
        for (parts, 0..) |p, k| if (p) |c| {
            t.int(@intCast(k));
            try w.print("{s}\n{raw}\n", .{ c.percent_encoded, c });
        };
        t.int(if (u.port) |p| p else -1);
        try w.print("{}\n", .{u});
    }
    var all: [256]u8 = undefined;
    for (0..256) |i| all[i] = @intCast(i);
    const c = std.Uri.Component{ .raw = &all };
    try w.print("{%}\n{user}\n{password}\n{host}\n{path}\n{query}\n{fragment}\n", .{ c, c, c, c, c, c, c });
}
