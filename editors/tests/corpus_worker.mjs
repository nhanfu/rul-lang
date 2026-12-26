import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import path from "node:path";
import { parentPort, workerData } from "node:worker_threads";
import { ROOT, grammars, kindOf, paint } from "./textmate.mjs";

const KINDS = { 1: "word", 2: "integer", 3: "float", 4: "string" };

function tool(name, args, input) {
  const run = spawnSync(path.join(ROOT, "selfhost/build", name), args, { input, maxBuffer: 1 << 28 });
  return { ok: run.status === 0, out: run.stdout.toString("latin1") };
}

function* compilerTokens(dump, source) {
  const row = /(\d+) (\d+):(\d+) ("(?:\\[^]|[^"\\\n])*"|[^\n]*)\n/y;
  let line = 1, start = 0, at = 0;
  for (let m = row.exec(dump); m; m = row.exec(dump)) {
    if (m[1] === "0") return;
    for (; line < Number(m[2]); line++) at = start = source.indexOf("\n", at) + 1;
    const begin = start + Number(m[3]) - 1;
    if (source.slice(begin, begin + m[4].length) !== m[4]) throw new Error(`position of ${m[4]} at ${m[2]}:${m[3]}`);
    at = begin + m[4].length;
    yield { start: begin, end: at, kind: KINDS[m[1]] ?? "operator", text: m[4], place: `${m[2]}:${m[3]}` };
  }
}

function compare(grammar, source, dump) {
  const painted = paint(grammar, source).filter((t) => t.text.trim() || kindOf(t.scopes) === "string");
  let i = 0;
  const outside = (limit) => {
    for (; i < painted.length && painted[i].start < limit; i++) {
      if (kindOf(painted[i].scopes) !== "comment") return `${painted[i].line}:${painted[i].column} ${painted[i].text}: not a token`;
    }
  };
  let count = 0;
  for (const token of compilerTokens(dump, source)) {
    const wrong = outside(token.start);
    if (wrong) return { wrong };
    const first = painted[i];
    let end = first?.start;
    const kinds = new Set();
    do {
      if (!painted[i]) break;
      kinds.add(kindOf(painted[i].scopes));
      end = painted[i++].end;
    } while (token.kind === "string" && end < token.end);
    if (first?.start !== token.start || end !== token.end || kinds.size !== 1 || !kinds.has(token.kind)) {
      return { wrong: `${token.place} ${token.text}: ${token.kind}, painted ${[...kinds]} ${first?.text}` };
    }
    count++;
  }
  return { wrong: outside(Infinity), count };
}

const FIRST = /^(keyword\.control\.directive|support\.function\.opcode|variable\.other\.(node|local|constant|member)|punctuation\.bracket\.curly)\.rul$/;

function firstWords(grammar, source) {
  const seen = new Set();
  let count = 0;
  for (const token of paint(grammar, source)) {
    if (seen.has(token.line) || !token.text.trim()) continue;
    seen.add(token.line);
    if (kindOf(token.scopes) === "comment") continue;
    if (!FIRST.test(token.scopes.at(-1))) return { wrong: `${token.line}:${token.column} ${token.text}: ${token.scopes.at(-1)}` };
    count++;
  }
  return { count };
}

const { rux, rul } = await grammars();
const result = { rux: 0, rul: 0, tokens: 0, lines: 0, skipped: [], refused: 0, wrong: [] };
for (const name of workerData) {
  const bytes = readFileSync(path.join(ROOT, name));
  const source = bytes.toString("latin1");
  const isRux = name.endsWith(".rux");
  const run = isRux ? tool("rux", ["x.rux", "--tokens"], bytes) : tool("asm", [], bytes);
  if (!run.ok) {
    if (isRux) result.skipped.push(name);
    else result.refused++;
    continue;
  }
  const { wrong, count = 0 } = isRux ? compare(rux, source, run.out) : firstWords(rul, source);
  if (wrong) result.wrong.push(`${name}:${wrong}`);
  else if (isRux) { result.rux++; result.tokens += count; }
  else { result.rul++; result.lines += count; }
}
parentPort.postMessage(result);
