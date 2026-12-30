import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";
import path from "node:path";

const load = createRequire(import.meta.url);
const textmate = load("vscode-textmate");
const oniguruma = load("vscode-oniguruma");

export const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../../..");

export async function grammars() {
  const folder = path.join(ROOT, "tools/editors/vscode");
  const { contributes } = JSON.parse(readFileSync(path.join(folder, "package.json"), "utf8"));
  const files = new Map(contributes.grammars.map((g) => [g.scopeName, path.join(folder, g.path)]));
  const wasm = readFileSync(load.resolve("vscode-oniguruma/release/onig.wasm"));
  await oniguruma.loadWASM(wasm.buffer.slice(wasm.byteOffset, wasm.byteOffset + wasm.byteLength));
  const registry = new textmate.Registry({
    onigLib: Promise.resolve({
      createOnigScanner: (patterns) => new oniguruma.OnigScanner(patterns),
      createOnigString: (text) => new oniguruma.OnigString(text),
    }),
    loadGrammar: async (name) => textmate.parseRawGrammar(readFileSync(files.get(name), "utf8"), files.get(name)),
  });
  return { rux: await registry.loadGrammar("source.rux"), rul: await registry.loadGrammar("source.rul") };
}

export function paint(grammar, text) {
  let stack = textmate.INITIAL;
  let at = 0;
  const found = [];
  text.split("\n").forEach((line, index) => {
    const result = grammar.tokenizeLine(line, stack);
    stack = result.ruleStack;
    for (const token of result.tokens) {
      const end = Math.min(token.endIndex, line.length);
      if (end > token.startIndex) {
        found.push({
          line: index + 1, column: token.startIndex + 1, start: at + token.startIndex, end: at + end,
          text: line.slice(token.startIndex, end), scopes: token.scopes,
        });
      }
    }
    at += line.length + 1;
  });
  return found;
}

export function kindOf(scopes) {
  if (scopes.some((s) => s.startsWith("string."))) return "string";
  if (scopes.some((s) => s.startsWith("comment."))) return "comment";
  const scope = scopes.at(-1);
  if (scope.startsWith("constant.numeric.float")) return "float";
  if (scope.startsWith("constant.numeric.")) return "integer";
  if (/^(keyword\.operator|punctuation)\./.test(scope)) return "operator";
  return /^(source|meta)\./.test(scope) ? "none" : "word";
}
