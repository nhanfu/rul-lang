// Runs FTLC's C tokenizer (RawLexer::run of src/front/lexer_raw.cpp, unmodified, with its interner from
// src/support/common.h) on the same generated C-like text as ../lexer.rux.
// Compile with -DFTL_LEX_SWAR to get FTLC's own code without SSE2, the variant that the Rux port follows.
#include "support/support.cpp"
#include "front/lexer_raw.cpp"
#include <cstdio>
#include <cstdlib>
#include <cstring>

namespace Ftl {
// Defined in the parts of FTLC that the raw lexer reaches only for text that is not generated here.
void fatal_unsupported(SrcLoc, const UnsupportedFeature&) { std::exit(4); }
const UnsupportedFeature* unsupported_suffix(StringView) { std::exit(4); }
bool builtin_header(StringView, bool, bool) { std::exit(4); }
}
using namespace Ftl;

static constexpr usize TEXT = 262144, NAMES = 1200, NAME_W = 24, ROUNDS = 100;
static char txt[TEXT + 1], names[NAMES * NAME_W];
static usize name_len[NAMES], pos;
static u64 seed = 88172645463325252ull;
static u64 rnd() {
    seed ^= seed << 13, seed ^= seed >> 7, seed ^= seed << 17;
    return seed >> 11;
}
static void ch(int c) { txt[pos++] = char(c); }
static const char* const kws[] = {
#define X(name, text) text,
    FTL_KEYWORDS(X)
#undef X
};
static const char* const ops[] = {"+", "-", "*", "=", "==", "!=", "<", ">", "<<", ">>", "<=", ">=", "&&", "||", "++",
                                  "--", "+=", "-=", "->", "&", "|", "^", "!", "<<=", ">>=", "/", "/=", "%", "%=", ".",
                                  "...", ":"};
static void text(const char* s) { while (*s) ch(*s++); }
static void name() {
    usize a = rnd() % NAMES, k = a * (rnd() % NAMES) / NAMES;
    for (usize j = 0; j < name_len[k]; ++j) ch(names[k * NAME_W + j]);
}
static void decimal(u64 v) {
    u64 p = 1;
    while (p * 10 <= v) p *= 10;
    for (; p; p /= 10) ch(int('0' + v / p % 10));
}
static void words(usize n) {
    for (usize j = 0; j < n; ++j) {
        u64 r = rnd() % 32;
        ch(r < 26 ? int('a' + r) : ' ');
    }
}
static void string_literal() {
    ch('"');
    usize n = rnd() % 5;
    for (usize j = 0; j < n; ++j) {
        words(rnd() % 8);
        u64 e = rnd() % 16;
        if (e < 4) ch('\\'), ch("nt\"\\"[e]);
    }
    ch('"');
}
static void token(u64 k) {
    if (k < 38) return name();
    if (k < 52) return text(kws[rnd() % std::size(kws)]);
    if (k < 75) return ch("(){}[];,?~"[rnd() % 10]);
    if (k < 87) return text(ops[rnd() % 32]);
    if (k < 94) return decimal(rnd() % 3 ? rnd() % 100 : rnd() % 1000000);
    if (k < 95) {
        decimal(rnd() % 100000);
        u64 s = rnd() % 4;
        return text(s == 0 ? "u" : s == 1 ? "UL" : s == 2 ? "ull" : "L");
    }
    if (k < 97) {
        text("0x");
        for (usize n = 1 + rnd() % 8; n; --n) ch("0123456789abcdef"[rnd() % 16]);
        return;
    }
    if (k < 99) return string_literal();
    ch('\'');
    u64 r = rnd() % 32;
    r < 26 ? ch(int('a' + r)) : text(r < 29 ? "\\n" : "\\\\");
    ch('\'');
}
static void line() {
    u64 r = rnd() % 32;
    if (r < 2) return ch('\n');
    if (r == 2) {
        text("#define ");
        name();
        ch(' ');
        decimal(rnd() % 1000);
        return ch('\n');
    }
    if (r == 3) {
        text("/* ");
        words(rnd() % 40);
        ch('\n');
        words(rnd() % 40);
        return text(" */\n");
    }
    for (u64 n = rnd() % 5; n; --n) text("    ");
    token(rnd() % 52);
    bool glue = false;
    for (u64 n = 2 + rnd() % 12; n; --n) {
        u64 k = rnd() % 100;
        bool single = k >= 52 && k < 75;
        if ((!single && !glue) || rnd() % 4 == 0) ch(' ');
        token(k);
        glue = single;
    }
    if (rnd() % 16 == 0) text(" // "), words(rnd() % 40);
    ch('\n');
}

int main() {
    for (usize k = 0; k < NAMES; ++k) {
        usize n = 1 + rnd() % 9;
        if (rnd() % 8 == 0) n += rnd() % 14;
        name_len[k] = n;
        for (usize j = 0; j < n; ++j) {
            u64 r = rnd();
            names[k * NAME_W + j] = char(j + 1 == n ? 'A' + r % 26 : r % 27 < 26 ? 'a' + r % 27 : '_');
        }
    }
    while (pos < TEXT - 600) line();
    while (pos < TEXT) ch('\n');
    init_keywords();
    u64 acc = 0;
    LexResult out;
    auto mix = [&](u64 x) { acc = (acc ^ x) * 1099511628211ull; };
    for (usize r = 0; r < ROUNDS; ++r) {
        out.tokens.clear();
        out.strings.clear();
        RawLexer lx(StringView(txt, TEXT), out, out.tokens);
        lx.run();
        mix(out.tokens.size()), mix(out.strings.size());
        for (usize i = r % 64, step = r + 1 == ROUNDS ? 1 : 64; i < out.tokens.size(); i += step) {
            u64 w[3];
            std::memcpy(w, &out.tokens[i], sizeof w);
            mix(w[0]), mix(w[1]), mix(w[2]);
        }
    }
    for (const String& s : out.strings) {
        mix(s.size());
        for (char c : s) mix(u8(c));
    }
#ifdef LEX_STATS
    usize kinds[256] = {};
    for (const Token& t : out.tokens) ++kinds[u8(t.kind)];
    for (usize k = 0; k < usize(Tok::Count); ++k) if (kinds[k]) std::fprintf(stderr, "%s=%zu ", token_name(Tok(k)), kinds[k]);
    std::fprintf(stderr, "\ntokens %zu strings %zu known_end %u syms %u kw %u\n", out.tokens.size(), out.strings.size(), S_known_end, interner().size(), first_ident_id);
    std::fprintf(stderr, "%.1500s\n", txt);
#endif
    std::printf("%020llu\n", (unsigned long long)(acc & 0x7fffffffffffffffull));
}
