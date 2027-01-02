import re

PART = r"[A-Za-z_][A-Za-z0-9_]*"
NAME = PART + r"(?:(?:\.|::)" + PART + ")*"
END = r"(?![A-Za-z0-9_]|(?:\.|::)[A-Za-z_])"
ESCAPE = r"\\(?:[\\\"nrt0]|x[0-9a-fA-F]{2})"
BLANK = r"\s+"
MAYBE = r"\s*"
BRACKETS = {"(": "round", ")": "round", "[": "square", "]": "square", "{": "curly", "}": "curly"}
MARKS = {",": "separator", ";": "terminator", ":": "separator", "::": "separator", ".": "accessor", "@": "attribute"}


def one_of(words):
    return "(?:" + "|".join(re.escape(w) for w in sorted(set(words), key=lambda w: (-len(w), w))) + ")"


class Builder:
    def __init__(self, suffix):
        self.suffix = suffix

    def scope(self, name):
        return f"{name}.{self.suffix}"

    def pieces(self, *pieces):
        text, captures = "", {}
        for piece in pieces:
            if isinstance(piece, str):
                text += piece
            else:
                captures[str(len(captures) + 1)] = {"name": self.scope(piece[1])}
                text += f"({piece[0]})"
        return text, captures

    def rule(self, *pieces):
        text, captures = self.pieces(*pieces)
        return {"match": text, "captures": captures}

    def block(self, name, begin, end, patterns):
        text, captures = self.pieces(*begin)
        last, end_captures = self.pieces(*end)
        return {
            "name": self.scope(f"meta.{name}"),
            "begin": text, "beginCaptures": captures,
            "end": last, "endCaptures": end_captures,
            "patterns": patterns,
        }

    def string(self, quote, kind, next_line):
        patterns = [
            self.rule((ESCAPE if quote == '"' else r"\\(?:[\\'nrt0]|x[0-9a-fA-F]{2})", "constant.character.escape")),
            self.rule((r"\\.", "invalid.illegal.escape")),
        ]
        if next_line:
            patterns.append(self.rule((r"\\\n", "constant.character.escape")))
        return {
            "name": self.scope(f"string.quoted.{kind}"),
            "begin": quote, "end": quote + r"|(?=\n)" if next_line else quote + "|$",
            "patterns": patterns,
        }

    def grammar(self, title, patterns):
        return {
            "name": title, "scopeName": f"source.{self.suffix}",
            "fileTypes": [self.suffix], "patterns": patterns,
        }


def rux_grammar(words, punctuation):
    b = Builder("rux")

    def word(*groups):
        return one_of(w for g in groups for w in words[g]) + END

    fn = word("fn_item")
    clause_words = word("requires", "ensures", "cost", "moves", "loop_clause", "loop_measure", "effects", "fn_cap", "use_item")
    follows = r"(?=\s+(?!" + clause_words + r")(?:[A-Za-z0-9_(]|!(?!=)|-[^\s=]))"
    contract = "keyword.other.contract"
    item, modifier = "storage.type", "storage.modifier"
    comment = b.rule((r"#[^\n]*", "comment.line.number-sign"))
    everything = {"include": "$self"}
    brackets = [t["text"] for t in punctuation if t["text"] in BRACKETS]
    marks = [t["text"] for t in punctuation if t["text"] in MARKS]
    operators = [t["text"] for t in punctuation if t["text"] not in BRACKETS and t["text"] not in MARKS]
    symbols = sorted(brackets + marks + operators, key=lambda t: (-len(t), t))

    def symbol(text):
        kind = "keyword.operator"
        if text in BRACKETS:
            kind = f"punctuation.bracket.{BRACKETS[text]}"
        elif text in MARKS:
            kind = f"punctuation.{MARKS[text]}"
        return b.rule((re.escape(text) + (r"(?![A-Za-z0-9_])" if text[-1].isalpha() else ""), kind))

    declaration = [
        b.rule((word("region_word") + r"(?!\s*\()", modifier)),
        b.rule((word("arena_word", "chan_word", "mut"), modifier)),
        b.rule((word("cap_item", "region_item"), item)),
        everything,
    ]
    patterns = [
        comment,
        b.string('"', "double", True),
        b.rule(("'" + PART, "entity.name.label")),
        b.rule(("@", "punctuation.attribute"), MAYBE, (word("attribute"), "storage.modifier.attribute")),
        b.block("cap", [r"^\s*", (word("cap_item"), item), r"(?=\s+[A-Za-z0-9])"], ["$"], [
            b.rule((word("capability"), "constant.language.capability")),
            b.rule((word("capability_auto"), "constant.language.capability")),
            everything,
        ]),
        b.block("declaration", [
            (word("region_item", "chan_item"), item), BLANK, (NAME, "variable.other"), MAYBE,
            (":(?!:)", "punctuation.separator"),
        ], ["$"], declaration),
        b.block("extern", [(word("extern_item"), item), r"(?=\s*\")"], ["$"], [
            b.rule((word("ffi_kind", "mut", "ffi_word"), modifier)),
            b.rule((word("ffi_return"), "storage.type.primitive")),
            everything,
        ]),
        # the limit of a function, `fn f() cap(FS_READ|STDIO)`: the capability words inside the parentheses
        b.block("fn_cap", [(word("fn_cap"), contract), MAYBE, (r"\(", "punctuation.bracket.round")],
                [(r"\)", "punctuation.bracket.round")], [
            b.rule((word("capability"), "constant.language.capability")),
            everything,
        ]),
        b.block("effects", [(word("effects"), contract), MAYBE, (r"\(", "punctuation.bracket.round")],
                [(r"\)", "punctuation.bracket.round")], [
            b.rule((word("effect_word", "effect_state"), modifier)),
            b.rule((word("region_word"), modifier)),
            everything,
        ]),
        b.rule((word("use_item"), contract), BLANK, (NAME, "entity.name.function"), r"(?=\s*\()"),
        b.rule(r"^\s*", (word("use_item"), item), BLANK, (NAME, "entity.name.namespace"),
               BLANK, (word("use_word"), "keyword.other"), BLANK, (NAME, "entity.name.namespace")),
        b.rule(r"^\s*", (word("use_item"), item), BLANK, (NAME + END, "entity.name.namespace"), r"(?!\s*\()"),
        b.rule((word("impl_item"), item), BLANK, (NAME, "entity.name.type"), BLANK, (word("impl_word"), "keyword.other")),
        b.rule((word("fn_item", "lemma_item"), item), BLANK, (NAME, "entity.name.function")),
        b.rule((fn, item)),
        b.rule((word("type_item"), item), BLANK, (NAME, "entity.name.type")),
        b.rule((word("item", "data_item"), item), r"(?=\s+[A-Za-z_])"),
        b.rule(r"^\s*", (word("default_item"), item), r"(?=\s+@)"),
        b.rule((word("fn_modifier"), modifier), r"(?=\s+" + fn + ")"),
        b.rule((word("item_modifier", "entry_item"), modifier), r"(?=\s+" + word("fn_item", "region_item", "chan_item") + ")"),
        b.rule((word("struct_modifier"), modifier), r"(?=\s+" + word("struct_modifier", "type_item") + ")"),
        b.rule((word("param_modifier"), modifier), r"(?=\s+" + NAME + r"\s*:)"),
        b.block("ensures", [(word("ensures"), contract), follows], [
            r"(?=[{}]|" + clause_words + follows + "|" + word("use_item", "effects") + r"\s*\(|" + fn + ")",
        ], [b.rule((word("result"), "variable.language.result")), everything]),
        b.rule((word("requires", "cost", "moves", "loop_clause", "loop_measure"), contract), follows),
        b.rule((word("forall"), contract), BLANK, (NAME, "variable.other"), BLANK, (word("forall_in"), contract)),
        b.rule((r"->", "keyword.operator"), MAYBE, (word("noreturn"), "storage.type.primitive")),
        b.rule((":", "punctuation.separator"), MAYBE, (word("mask_type"), "storage.type.primitive")),
        b.rule((word("statement"), "keyword.control")),
        b.rule((word("call"), "keyword.control"), r"(?=\s+" + NAME + r"\s*\[)"),
        b.rule((word("binding"), item)),
        b.rule((word("type"), "storage.type.primitive")),
        b.rule((word("null"), "constant.language.null")),
        b.rule((word("named_number"), "support.constant")),
        b.rule((word("builtin", "ghost"), "support.function.builtin"), r"(?=\s*\()"),
        b.rule((NAME, "entity.name.function.call"), r"(?=\s*\()"),
        b.rule((NAME, "variable.other")),
        b.rule((r"0[xX][0-9a-fA-F]*", "constant.numeric.hex")),
        b.rule((r"[0-9]+\.[0-9]+(?:[eE][+-]?[0-9]+)?", "constant.numeric.float")),
        b.rule((r"[0-9]+", "constant.numeric.integer")),
        *[symbol(text) for text in symbols],
    ]
    return b.grammar("Rux", patterns)


def rul_grammar(words):
    b = Builder("rul")
    start = r"(?<![^\s={}])"
    stop = r"(?=[\s#{}]|$)"
    edge = r"(?![A-Za-z0-9_])"
    before = r"(?<![A-Za-z0-9_.$%])"
    everything = {"include": "$self"}

    def line(group):
        return one_of(words[group]) + stop

    patterns = [
        b.rule((r"#[^\n]*", "comment.line.number-sign")),
        b.string('"', "double", False),
        b.string("'", "single", False),
        b.block("cap", [r"^\s*", (one_of(words["cap_line"]) + stop, "keyword.control.directive")], [r"$|(?=#)"], [
            b.rule((before + one_of(words["capability"]) + edge, "constant.language.capability")),
            everything,
        ]),
        b.rule(r"^\s*", (line("directive"), "keyword.control.directive"), BLANK,
               (one_of(words["link_kind"]) + stop, "storage.type")),
        b.rule(r"^\s*", (line("directive"), "keyword.control.directive"), r"(?!\s*[=\"'])"),
        b.rule(r"^\s*", (PART, "variable.other.constant"), r"(?=\s*=?\s*(?:[a-z]+\s+)?[\"'])"),
        b.rule(r"^\s*", (PART, "variable.other.member"), r"(?=\s*:\s)"),
        b.rule(before, (one_of(words["rule_key"]), "entity.other.attribute-name"), ("=", "keyword.operator"),
               (one_of(w for w in words["rule"] if not w.isdigit()) + edge, "support.constant.rule")),
        b.rule(before, (PART, "entity.other.attribute-name"), ("=(?!=)", "keyword.operator")),
        b.rule(start, (line("opcode"), "support.function.opcode")),
        b.rule((r"\$[^\s,=#{}\[\]()]*", "variable.other.node")),
        b.rule(start, (r"_(?=\s*=)", "variable.other.node")),
        b.rule((r"%[^\s,=#{}\[\]()]*", "variable.other.local")),
        b.rule(before, (one_of(words["lane"] + words["element"]) + edge, "storage.type.primitive")),
        b.rule(before, (one_of(words["state"] + words["role"] + words["policy"] + words["ffi_kind"]) + edge, "storage.modifier")),
        b.rule(before, (r"-?0[xX][0-9a-fA-F]+", "constant.numeric.hex")),
        b.rule(before, (r"-?[0-9]+(?:\.[0-9]+(?:[eE][+-]?[0-9]+)?|[eE][+-]?[0-9]+)", "constant.numeric.float")),
        b.rule(before, (r"-?[0-9]+", "constant.numeric.integer")),
        b.rule((r"[A-Za-z_][A-Za-z0-9_]*(?:(?:\.|::)[A-Za-z0-9_]+)*", "variable.other")),
        b.rule((r"[{}]", "punctuation.bracket.curly")),
        b.rule((r"->|\.\.=?|<<|>>|[-=|+*/%&^~()]", "keyword.operator")),
        b.rule((r"[,:]", "punctuation.separator")),
    ]
    return b.grammar("Rul", patterns)
