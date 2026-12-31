use io
use strings

type Kind = Number | Word | Symbol | Space

type Token = record
    kind: Kind
    lexeme: text max 64

function classify(ch: text) -> Kind
    if ch in "0123456789"
        return Number
    if ch in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_"
        return Word
    if ch == " "
        return Space
    return Symbol

function tokenize(src: text) -> list of Token
    tune "the input may be several GB, do not keep the whole token list in memory"
    let tokens = []
    let n = strings.length(src)
    let i = 0
    while i < n
        let kind = classify(strings.char_at(src, i))
        let start = i
        if kind == Number or kind == Word
            while i < n and classify(strings.char_at(src, i)) == kind
                increase i by 1
        else
            increase i by 1
        if kind != Space
            add Token(kind, strings.slice(src, start, i)) to tokens
    return tokens

main
    let src = io.read_all()
    for each t in tokenize(src) where t.kind != Space
        io.print("{t.kind} {t.lexeme}")
