const std = @import("std");

pub const Kind = enum(u8) {
    eof = 0,
    ident = 1,
    int = 2,
    float = 3,
    string = 4,
    lbrace = 5,
    rbrace = 6,
    lparen = 7,
    rparen = 8,
    lbracket = 9,
    rbracket = 10,
    comma = 11,
    colon = 12,
    semi = 13,
    at = 14,
    dot = 15,
    arrow = 16,
    fat_arrow = 17,
    assign = 18,
    plus = 19,
    minus = 20,
    star = 21,
    slash = 22,
    percent = 23,
    amp = 24,
    pipe = 25,
    caret = 26,
    shl = 27,
    shr = 28,
    shr_s = 29,
    lt = 30,
    gt = 31,
    le = 32,
    ge = 33,
    eq = 34,
    ne = 35,
    lt_u = 36,
    gt_u = 37,
    and_and = 38,
    or_or = 39,
    bang = 40,
    plus_eq = 41,
    minus_eq = 42,
    star_eq = 43,
    slash_eq = 44,
    percent_eq = 45,
    amp_eq = 46,
    pipe_eq = 47,
    caret_eq = 48,
    shl_eq = 49,
    shr_eq = 50,
    dot_dot = 51,
    colon_colon = 52,
    /// `?` begins a typed hole `?NAME: T`
    question = 53,
};

pub const Token = struct {
    kind: Kind,
    line: u32,
    col: u32,
    start: u32,
    end: u32,
};

pub const Diag = struct {
    line: u32 = 0,
    col: u32 = 0,
    msg: []const u8 = "",
    detail: []const u8 = "",
    /// the file of the error when it is not the program (a module)
    file: []const u8 = "",
};

pub const Error = error{ Syntax, OutOfMemory };

fn isIdentStart(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or c == '_';
}

fn isIdentChar(c: u8) bool {
    return isIdentStart(c) or (c >= '0' and c <= '9');
}

fn isDigit(c: u8) bool {
    return c >= '0' and c <= '9';
}

fn isHex(c: u8) bool {
    return isDigit(c) or (c >= 'a' and c <= 'f') or (c >= 'A' and c <= 'F');
}

pub fn lex(alloc: std.mem.Allocator, src: []const u8, diag: *Diag) Error![]Token {
    var toks: std.ArrayList(Token) = .empty;
    var i: usize = 0;
    var line: u32 = 1;
    var line_start: usize = 0;
    while (true) {
        while (i < src.len) {
            const c = src[i];
            if (c == '\n') {
                line += 1;
                i += 1;
                line_start = i;
            } else if (c == ' ' or c == '\t' or c == '\r') {
                i += 1;
            } else if (c == '#') {
                while (i < src.len and src[i] != '\n') i += 1;
            } else break;
        }
        const col: u32 = @intCast(i - line_start + 1);
        if (i >= src.len) {
            try toks.append(alloc, .{ .kind = .eof, .line = line, .col = col, .start = @intCast(i), .end = @intCast(i) });
            break;
        }
        const start = i;
        const c = src[i];
        var kind: Kind = undefined;
        const at = struct {
            fn get(s: []const u8, k: usize) u8 {
                return if (k < s.len) s[k] else 0;
            }
        }.get;
        if (isIdentStart(c) or (c == '\'' and isIdentStart(at(src, i + 1)))) {
            i += 1;
            while (true) {
                while (i < src.len and isIdentChar(src[i])) i += 1;
                if (at(src, i) == '.' and isIdentStart(at(src, i + 1))) {
                    i += 1;
                } else if (at(src, i) == ':' and at(src, i + 1) == ':' and isIdentStart(at(src, i + 2))) {
                    i += 2;
                } else break;
            }
            kind = .ident;
        } else if (isDigit(c)) {
            if (c == '0' and (at(src, i + 1) == 'x' or at(src, i + 1) == 'X')) {
                i += 2;
                while (i < src.len and isHex(src[i])) i += 1;
                kind = .int;
            } else {
                while (i < src.len and isDigit(src[i])) i += 1;
                kind = .int;
                if (at(src, i) == '.' and isDigit(at(src, i + 1))) {
                    i += 1;
                    while (i < src.len and isDigit(src[i])) i += 1;
                    kind = .float;
                    if (at(src, i) == 'e' or at(src, i) == 'E') {
                        var j = i + 1;
                        if (at(src, j) == '+' or at(src, j) == '-') j += 1;
                        if (isDigit(at(src, j))) {
                            while (j < src.len and isDigit(src[j])) j += 1;
                            i = j;
                        }
                    }
                }
            }
        } else if (c == '"') {
            i += 1;
            while (true) {
                if (i >= src.len or src[i] == '\n') {
                    diag.* = .{ .line = line, .col = col, .msg = "unterminated string" };
                    return error.Syntax;
                }
                if (src[i] == '\\') {
                    i += 2;
                    if (i > src.len) i = src.len;
                    continue;
                }
                if (src[i] == '"') {
                    i += 1;
                    break;
                }
                i += 1;
            }
            kind = .string;
        } else {
            const c1 = at(src, i + 1);
            const c2 = at(src, i + 2);
            const op = struct {
                kind: Kind,
                len: usize,
            };
            const r: op = switch (c) {
                '{' => .{ .kind = .lbrace, .len = 1 },
                '}' => .{ .kind = .rbrace, .len = 1 },
                '(' => .{ .kind = .lparen, .len = 1 },
                ')' => .{ .kind = .rparen, .len = 1 },
                '[' => .{ .kind = .lbracket, .len = 1 },
                ']' => .{ .kind = .rbracket, .len = 1 },
                ',' => .{ .kind = .comma, .len = 1 },
                ';' => .{ .kind = .semi, .len = 1 },
                '@' => .{ .kind = .at, .len = 1 },
                '?' => .{ .kind = .question, .len = 1 },
                ':' => if (c1 == ':') .{ .kind = .colon_colon, .len = 2 } else .{ .kind = .colon, .len = 1 },
                '.' => if (c1 == '.') .{ .kind = .dot_dot, .len = 2 } else .{ .kind = .dot, .len = 1 },
                '-' => if (c1 == '>') .{ .kind = .arrow, .len = 2 } else if (c1 == '=') .{ .kind = .minus_eq, .len = 2 } else .{ .kind = .minus, .len = 1 },
                '=' => if (c1 == '>') .{ .kind = .fat_arrow, .len = 2 } else if (c1 == '=') .{ .kind = .eq, .len = 2 } else .{ .kind = .assign, .len = 1 },
                '+' => if (c1 == '=') .{ .kind = .plus_eq, .len = 2 } else .{ .kind = .plus, .len = 1 },
                '*' => if (c1 == '=') .{ .kind = .star_eq, .len = 2 } else .{ .kind = .star, .len = 1 },
                '/' => if (c1 == '=') .{ .kind = .slash_eq, .len = 2 } else .{ .kind = .slash, .len = 1 },
                '%' => if (c1 == '=') .{ .kind = .percent_eq, .len = 2 } else .{ .kind = .percent, .len = 1 },
                '^' => if (c1 == '=') .{ .kind = .caret_eq, .len = 2 } else .{ .kind = .caret, .len = 1 },
                '!' => if (c1 == '=') .{ .kind = .ne, .len = 2 } else .{ .kind = .bang, .len = 1 },
                '&' => if (c1 == '&') .{ .kind = .and_and, .len = 2 } else if (c1 == '=') .{ .kind = .amp_eq, .len = 2 } else .{ .kind = .amp, .len = 1 },
                '|' => if (c1 == '|') .{ .kind = .or_or, .len = 2 } else if (c1 == '=') .{ .kind = .pipe_eq, .len = 2 } else .{ .kind = .pipe, .len = 1 },
                '<' => if (c1 == '<') (if (c2 == '=') op{ .kind = .shl_eq, .len = 3 } else op{ .kind = .shl, .len = 2 }) else if (c1 == '=') .{ .kind = .le, .len = 2 } else if (c1 == 'u' and !isIdentChar(c2)) .{ .kind = .lt_u, .len = 2 } else .{ .kind = .lt, .len = 1 },
                '>' => if (c1 == '>') (if (c2 == 's' and !isIdentChar(at(src, i + 3))) op{ .kind = .shr_s, .len = 3 } else if (c2 == '=') op{ .kind = .shr_eq, .len = 3 } else op{ .kind = .shr, .len = 2 }) else if (c1 == '=') .{ .kind = .ge, .len = 2 } else if (c1 == 'u' and !isIdentChar(c2)) .{ .kind = .gt_u, .len = 2 } else .{ .kind = .gt, .len = 1 },
                else => {
                    diag.* = .{ .line = line, .col = col, .msg = "unexpected character" };
                    return error.Syntax;
                },
            };
            kind = r.kind;
            i += r.len;
        }
        if (kind == .lbrace and toks.items.len > 0) {
            const prev = toks.items[toks.items.len - 1];
            if (prev.kind == .ident and std.mem.eql(u8, src[prev.start..prev.end], "asm")) {
                diag.* = .{ .line = prev.line, .col = prev.col, .msg = "`asm { }` blocks are not Rux: write the function in Rux" };
                return error.Syntax;
            }
        }
        try toks.append(alloc, .{ .kind = kind, .line = line, .col = col, .start = @intCast(start), .end = @intCast(i) });
    }
    return toks.items;
}

pub fn dump(w: *std.Io.Writer, src: []const u8, toks: []const Token) !void {
    for (toks) |t| {
        try w.print("{d} {d}:{d} {s}\n", .{ @intFromEnum(t.kind), t.line, t.col, src[t.start..t.end] });
    }
}
