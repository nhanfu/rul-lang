#include "tree_sitter/parser.h"

enum TokenType { COMMENT, LESS_UNSIGNED, GREATER_UNSIGNED, SHIFT_SIGNED, STRING_CONTENT };

void *tree_sitter_rux_external_scanner_create(void) { return NULL; }
void tree_sitter_rux_external_scanner_destroy(void *payload) {}
unsigned tree_sitter_rux_external_scanner_serialize(void *payload, char *buffer) { return 0; }
void tree_sitter_rux_external_scanner_deserialize(void *payload, const char *buffer, unsigned length) {}

static bool continues_name(int32_t c) {
  return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_';
}

static bool finish(TSLexer *lexer, enum TokenType type) {
  lexer->mark_end(lexer);
  if (continues_name(lexer->lookahead)) return false;
  lexer->result_symbol = type;
  return true;
}

static bool string_content(TSLexer *lexer) {
  bool found = false;
  while (!lexer->eof(lexer) && lexer->lookahead != '"' && lexer->lookahead != '\\' && lexer->lookahead != '\n') {
    lexer->advance(lexer, false);
    found = true;
  }
  lexer->result_symbol = STRING_CONTENT;
  return found;
}

bool tree_sitter_rux_external_scanner_scan(void *payload, TSLexer *lexer, const bool *valid_symbols) {
  if (valid_symbols[STRING_CONTENT] && !valid_symbols[LESS_UNSIGNED]) return string_content(lexer);
  while (lexer->lookahead == ' ' || lexer->lookahead == '\t' || lexer->lookahead == '\r' || lexer->lookahead == '\n') {
    lexer->advance(lexer, true);
  }
  if (lexer->lookahead == '#' && valid_symbols[COMMENT]) {
    while (!lexer->eof(lexer) && lexer->lookahead != '\n') lexer->advance(lexer, false);
    lexer->result_symbol = COMMENT;
    return true;
  }
  if (lexer->lookahead == '<' && valid_symbols[LESS_UNSIGNED]) {
    lexer->advance(lexer, false);
    if (lexer->lookahead != 'u') return false;
    lexer->advance(lexer, false);
    return finish(lexer, LESS_UNSIGNED);
  }
  if (lexer->lookahead == '>' && (valid_symbols[GREATER_UNSIGNED] || valid_symbols[SHIFT_SIGNED])) {
    lexer->advance(lexer, false);
    if (lexer->lookahead == 'u' && valid_symbols[GREATER_UNSIGNED]) {
      lexer->advance(lexer, false);
      return finish(lexer, GREATER_UNSIGNED);
    }
    if (lexer->lookahead != '>' || !valid_symbols[SHIFT_SIGNED]) return false;
    lexer->advance(lexer, false);
    if (lexer->lookahead != 's') return false;
    lexer->advance(lexer, false);
    return finish(lexer, SHIFT_SIGNED);
  }
  return false;
}
