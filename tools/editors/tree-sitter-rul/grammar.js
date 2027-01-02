/// <reference types="tree-sitter-cli/dsl" />

module.exports = grammar({
  name: "rul",

  extras: ($) => [/[ \t\r\u00a0]/, $.comment],

  rules: {
    source_file: ($) => seq(repeat(seq(optional($.statement), /\n/)), optional($.statement)),

    comment: () => token(seq("#", /[^\n]*/)),

    statement: ($) => prec.right(repeat1($._item)),

    _item: ($) => choice($.word, $.number, $.string, $.node_name, $.local_name, $.operator, $.block, "="),

    block: ($) => seq("{", repeat(choice($.statement, /\n/)), "}"),

    word: () => /[A-Za-z_][A-Za-z0-9_]*((\.|::)[A-Za-z0-9_]+)*/,
    number: () => token(prec(1, /-?(0[xX][0-9a-fA-F]+|[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]+)?)/)),
    node_name: () => /\$[^ \t\r\n,=#{}\[\]()]*/,
    local_name: () => /%[^ \t\r\n,=#{}\[\]()]*/,
    string: ($) =>
      choice(
        seq('"', repeat(choice(token.immediate(prec(1, /[^"\\\n]+/)), $.escape_sequence)), token.immediate('"')),
        seq("'", repeat(choice(token.immediate(prec(1, /[^'\\\n]+/)), $.escape_sequence)), token.immediate("'")),
      ),
    escape_sequence: () => token.immediate(seq("\\", choice(/x[0-9a-fA-F]{2}/, /[^x\n]/))),
    operator: () => token(prec(-1, /->|\.\.=?|<<|>>|[^ \t\r\n#A-Za-z0-9_{}"'=$%]/)),
  },
});
