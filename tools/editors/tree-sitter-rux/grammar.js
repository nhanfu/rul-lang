/// <reference types="tree-sitter-cli/dsl" />

const words = require("../generated.json").rux;

const OUTSIDE = new Set(["gpu", "on", "workgroup"]);
const KNOWN = new Set(Object.values(words).flat());

function w(word) {
  if (!KNOWN.has(word) && !OUTSIDE.has(word)) throw new Error(`${word} is not a word of the compiler (words.json)`);
  return word;
}

const anyOf = (...list) => choice(...list.map(w));
const commas = (rule) => optional(seq(rule, repeat(seq(",", rule)), optional(",")));

const EXTERNAL = { "<u": "_less_unsigned", ">u": "_greater_unsigned", ">>s": "_shift_signed" };

const BINARY = [
  [1, ["||"]],
  [2, ["&&"]],
  [3, ["==", "!=", "<", ">", "<=", ">=", "<u", ">u"]],
  [4, ["|"]],
  [5, ["^"]],
  [6, ["&"]],
  [7, ["<<", ">>", ">>s"]],
  [8, ["+", "-"]],
  [9, ["*", "/", "%"]],
];

const ASSIGN = ["=", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "<<=", ">>="];

module.exports = grammar({
  name: "rux",

  word: ($) => $.identifier,

  extras: ($) => [/[ \t\r\n]/, $.comment],

  supertypes: ($) => [$._item, $._statement, $._expression],

  externals: ($) => [$.comment, $._less_unsigned, $._greater_unsigned, $._shift_signed, $.string_content],

  conflicts: ($) => [
    [$._expression, $.record_literal],
  ],

  rules: {
    source_file: ($) => repeat($._item),

        identifier: () => /[A-Za-z_][A-Za-z0-9_]*((\.|::)[A-Za-z_][A-Za-z0-9_]*)*/,
    label: () => /'[A-Za-z_][A-Za-z0-9_]*/,
    integer: () => token(choice(/0[xX][0-9a-fA-F]*/, /[0-9]+/)),
    float: () => /[0-9]+\.[0-9]+([eE][+-]?[0-9]+)?/,

    string: ($) =>
      seq(
        '"',
        repeat(choice($.string_content, $.escape_sequence)),
        token.immediate('"'),
      ),
    escape_sequence: () => token.immediate(seq("\\", choice(/x[0-9a-fA-F]{2}/, /[^x]/, /\n/))),

    _item: ($) =>
      choice(
        $.function_item,
        $.struct_item,
        $.enum_item,
        $.trait_item,
        $.impl_item,
        $.lemma_item,
        $.type_item,
        $.const_item,
        $.use_item,
        $.cap_item,
        $.mem_item,
        $.module_item,
        $.region_item,
        $.channel_item,
        $.extern_item,
        $.fntable_item,
        $.data_item,
        $.default_item,
        $.test_item,
        $.attribute,
        ";",
      ),

    modifier: () =>
      anyOf(
        "private", "pipeline", "kernel", "worker", "spec", "pure", "coro",
        "entry", "linear", "export", "import", "opaque", "unique", "gpu",
      ),

    function_item: ($) =>
      prec.right(
        seq(
          repeat($.modifier),
          w("fn"),
          field("name", $.identifier),
          optional($.type_parameters),
          field("parameters", $.parameters),
          optional(seq("->", field("result", $._type))),
          repeat($._header_clause),
          optional(field("body", $.block)),
        ),
      ),

    type_parameters: ($) => seq("<", commas($.type_parameter), ">"),
    type_parameter: ($) => seq($.identifier, optional(seq(":", $._type))),

    parameters: ($) => seq("(", commas($.parameter), ")"),
    parameter: ($) =>
      seq(
        optional(alias(w("own"), $.modifier)),
        field("name", choice($.identifier, alias(w("own"), $.identifier))),
        ":",
        field("type", $._type),
      ),

    _header_clause: ($) =>
      choice(
        $.requires_clause,
        $.ensures_clause,
        $.cost_clause,
        $.effects_clause,
        $.capability_limit,
        $.lemma_use,
        $.moves_clause,
        $.attribute,
      ),
    requires_clause: ($) => seq(w("requires"), $._expression),
    ensures_clause: ($) => seq(w("ensures"), $._expression),
    cost_clause: ($) => seq(anyOf("cost", "cost_min"), $._expression),
    effects_clause: ($) => seq(w("effects"), "(", repeat($._token), ")"),
    capability_limit: ($) => seq(w("cap"), "(", repeat(choice($.identifier, "|", ",")), ")"),
    lemma_use: ($) => seq(w("use"), field("name", $.identifier), "(", $._expression, ")"),
    moves_clause: ($) => seq(w("moves"), $.identifier, repeat(seq(",", $.identifier))),

    _token: ($) =>
      choice(
        $.identifier, $.integer, $.float, $.string, ",", "->", ":", ".", "..", "|", "=",
        seq("(", repeat($._token), ")"),
        seq("[", repeat($._token), "]"),
        seq("{", repeat($._token), "}"),
      ),

    attribute: ($) =>
      prec.right(seq("@", field("name", $.identifier), optional($.attribute_arguments))),
    attribute_arguments: ($) => seq("(", commas($._expression), ")"),

    struct_item: ($) =>
      seq(
        repeat($.modifier),
        w("struct"),
        field("name", $.identifier),
        optional($.type_parameters),
        "{",
        repeat(choice($.field_declaration, ",", ";")),
        "}",
      ),
    field_declaration: ($) => seq(field("name", $.identifier), ":", field("type", $._type)),

    enum_item: ($) =>
      seq(
        repeat($.modifier),
        w("enum"),
        field("name", $.identifier),
        optional($.type_parameters),
        "{",
        repeat(choice($.enum_variant, ",")),
        "}",
      ),
    enum_variant: ($) => prec.right(seq(field("name", $.identifier), optional(seq("(", commas($._type), ")")))),

    trait_item: ($) =>
      seq(w("trait"), field("name", $.identifier), "{", repeat($.function_item), "}"),
    impl_item: ($) =>
      seq(
        w("impl"),
        field("trait", $.identifier),
        w("for"),
        field("type", $.identifier),
        "{",
        repeat(choice($.impl_binding, ",")),
        "}",
      ),
    impl_binding: ($) => seq($.identifier, "=", $.identifier),

    lemma_item: ($) =>
      seq(w("lemma"), field("name", $.identifier), $.parameters, repeat($.ensures_clause), $.block),

    type_item: ($) =>
      prec.right(
        seq(
          repeat($.modifier),
          anyOf("type", "range"),
          field("name", $.identifier),
          "=",
          $._type,
          optional(seq(w("where"), $._expression)),
          optional(seq("..", $._expression)),
        ),
      ),

    const_item: ($) =>
      seq(repeat($.modifier), w("const"), field("name", $.identifier), "=", $._expression),

    use_item: ($) =>
      prec.right(
        seq(
          anyOf("use", "part"),
          field("path", $.identifier),
          optional(seq(w("as"), field("alias", $.identifier))),
          optional(seq("{", commas($.identifier), "}")),
        ),
      ),

    cap_item: ($) => prec.right(seq(w("cap"), $._capability, repeat(seq("|", $._capability)))),
    _capability: ($) => choice($.identifier, $.integer),

    mem_item: ($) => seq(w("mem"), choice($.integer, $.identifier)),
    module_item: ($) => seq(w("module"), field("name", $.identifier)),

    region_item: ($) => prec.right(seq(repeat($.modifier), $._region)),
    local_region: ($) => $._region,
    _region: ($) =>
      prec.right(
        seq(
          w("arena"),
          field("name", $.identifier),
          ":",
          optional(field("type", $._type)),
          repeat($.region_clause),
        ),
      ),
    region_clause: ($) =>
      prec.right(
        choice(
          seq(anyOf("slot", "len", "min", "max", "align", "ver"), $._size),
          anyOf("input", "output", "mut"),
          seq(w("range"), $._expression, "..", $._expression),
          seq(w("on"), anyOf("gpu", "workgroup"), optional(alias(w("max"), $.identifier)), optional($._size)),
        ),
      ),
    _size: ($) => choice($.integer, $.identifier, $.string),

    channel_item: ($) =>
      prec.right(seq(repeat($.modifier), w("chan"), field("name", $.identifier), ":", repeat($.channel_clause))),
    channel_clause: ($) =>
      prec.right(
        choice(
          seq(anyOf("slot", "cap", "max"), $._size),
          seq(w("kind"), $._type),
        ),
      ),

    extern_item: ($) =>
      prec.right(
        seq(
          w("extern"),
          field("library", $.string),
          w("fn"),
          field("name", $.identifier),
          "(",
          commas($.foreign_parameter),
          ")",
          optional(seq("->", $._type)),
          optional(w("worker_safe")),
        ),
      ),
    foreign_parameter: ($) => seq($.identifier, optional(seq("(", $.integer, ")"))),

    fntable_item: ($) =>
      seq(w("fntable"), field("name", $.identifier), "=", "[", commas($.identifier), "]"),

    data_item: ($) => seq(repeat($.modifier), w("data"), field("name", $.identifier), "{", repeat($._token), "}"),

    default_item: ($) => prec.right(seq(w("default"), repeat1($.attribute))),

    test_item: ($) =>
      seq(
        w("test"),
        field("name", $.string),
        repeat(choice($.attribute, $.capability_limit, seq(w("cap"), $._capability, repeat(seq("|", $._capability))), $.parameters)),
        field("body", $.block),
      ),

    _type: ($) =>
      choice(
        $.identifier,
        $.generic_type,
        $.array_type,
        $.arena_type,
        $.bounded_type,
      ),
    generic_type: ($) => seq($.identifier, "<", commas($._type), ">"),
    array_type: ($) => seq("[", $._type, ";", $._size, "]"),
    arena_type: ($) => prec.right(seq(w("arena"), $._type)),
    bounded_type: ($) => seq(w("Fin"), choice($.integer, $.identifier)),

    block: ($) => seq("{", repeat($._statement), "}"),

    _statement: ($) =>
      choice(
        $.let_statement,
        $.assignment_statement,
        $.expression_statement,
        $.try_statement,
        $.if_statement,
        $.while_statement,
        $.loop_statement,
        $.labeled_statement,
        $.break_statement,
        $.continue_statement,
        $.return_statement,
        $.switch_statement,
        $.lease_statement,
        alias($.local_region, $.region_item),
        ";",
      ),

    let_statement: ($) =>
      prec.right(
        seq(
          anyOf("let", "var"),
          field("name", $.identifier),
          optional(seq(":", field("type", $._type))),
          optional(seq("=", field("value", choice($.try_expression, $._value)))),
        ),
      ),

    _value: ($) => choice($._expression, $.record_literal),

    assignment_statement: ($) =>
      seq(field("left", $._expression), choice(...ASSIGN), field("right", $._expression)),
    expression_statement: ($) => $._expression,

    try_statement: ($) => seq(w("try"), $._expression),
    try_expression: ($) => seq(w("try"), $._expression),

    if_statement: ($) =>
      prec.right(
        seq(
          w("if"),
          field("condition", $._expression),
          field("consequence", $.block),
          optional(seq(w("else"), field("alternative", choice($.if_statement, $.block)))),
        ),
      ),

    while_statement: ($) =>
      seq(
        w("while"),
        field("condition", $._expression),
        repeat($._loop_clause),
        field("body", $.block),
      ),
    loop_statement: ($) => seq(w("loop"), repeat($._loop_clause), field("body", $.block)),
    _loop_clause: ($) => choice($.attribute, $.iterations_clause, $.invariant_clause),
    iterations_clause: ($) => seq(w("iterations"), $.identifier, "<=", $._expression),
    invariant_clause: ($) => seq(w("invariant"), $._expression),

    labeled_statement: ($) => seq($.label, ":", choice($.while_statement, $.loop_statement)),

    break_statement: ($) =>
      prec.right(seq(w("break"), optional($.label), optional(seq(w("if"), $._expression)))),
    continue_statement: ($) =>
      prec.right(seq(w("continue"), optional($.label), optional(seq(w("if"), $._expression)))),
    return_statement: ($) =>
      prec.right(seq(w("return"), optional(choice($.try_expression, $._value)))),

    switch_statement: ($) =>
      seq(w("switch"), field("value", $._expression), "{", repeat(choice($.switch_arm, ",")), "}"),
    switch_arm: ($) =>
      seq(field("pattern", choice($._expression, alias(w("else"), $.else_pattern))), "=>", field("body", $.block)),

    lease_statement: ($) => seq(w("lease"), field("name", $.identifier), field("body", $.block)),

    _expression: ($) =>
      choice(
        $.identifier,
        $.integer,
        $.float,
        $.string,
        $.call_expression,
        $.table_call,
        $.marked_argument,
        $.parenthesized_expression,
        $.unary_expression,
        $.binary_expression,
        $.index_expression,
        $.field_expression,
        $.if_expression,
        $.forall_expression,
        alias(w("mut"), $.identifier),
        alias(w("move"), $.identifier),
        alias(w("call"), $.identifier),
      ),

    parenthesized_expression: ($) => seq("(", $._expression, ")"),
    unary_expression: ($) => prec(10, seq(choice("-", "!"), $._expression)),
    binary_expression: ($) =>
      choice(
        ...BINARY.flatMap(([level, operators]) =>
          operators.map((operator) =>
            prec.left(
              level,
              seq(
                field("left", $._expression),
                field("operator", EXTERNAL[operator] ? alias($[EXTERNAL[operator]], operator) : operator),
                field("right", $._expression),
              ),
            ),
          ),
        ),
      ),

    call_expression: ($) =>
      prec.right(12, seq(field("function", choice($.identifier, alias(w("mut"), $.identifier), alias(w("move"), $.identifier), alias(w("call"), $.identifier))), field("arguments", $.arguments), repeat($.attribute))),
    arguments: ($) => seq("(", commas($._expression), ")"),
    table_call: ($) =>
      prec(12, seq(w("call"), field("table", $.identifier), "[", $._expression, "]", $.arguments)),
    marked_argument: ($) => prec(12, seq(anyOf("mut", "move"), $.identifier)),

    index_expression: ($) =>
      prec.left(11, seq($._expression, "[", $._expression, "]", optional($.attribute))),
    field_expression: ($) => prec.left(11, seq($.index_expression, ".", field("field", $.identifier))),

    if_expression: ($) =>
      seq(
        w("if"),
        field("condition", $._expression),
        "@",
        w("sig"),
        "(",
        $.identifier,
        ")",
        "{",
        $._expression,
        "}",
        w("else"),
        "{",
        $._expression,
        "}",
      ),

    forall_expression: ($) =>
      prec.right(0, seq(w("forall"), $.identifier, w("in"), $.integer, "..", $._expression, ":", $._expression)),

    record_literal: ($) =>
      seq(field("name", $.identifier), optional($.type_arguments), "{", commas($.field_initializer), "}"),
    type_arguments: ($) => seq("<", commas($._type), ">"),
    field_initializer: ($) =>
      seq(field("name", $.identifier), ":", field("value", choice($.array_literal, $._value))),
    array_literal: ($) =>
      seq("[", optional(choice(seq($._expression, ";", $.integer), seq($._expression, repeat(seq(",", $._expression)), optional(",")))), "]"),
  },
});
