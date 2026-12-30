import { execFileSync } from "node:child_process";
import { existsSync, readFileSync, readdirSync, statSync, writeFileSync } from "node:fs";
import { availableParallelism } from "node:os";
import path from "node:path";
import { Worker } from "node:worker_threads";
import { ROOT, grammars, paint } from "./textmate.mjs";

const SAMPLES = path.join(ROOT, "tools/editors/tests/scopes");
let passed = 0, failed = 0;

function check(name, good, detail) {
  good ? passed++ : failed++;
  console.log(good ? `PASS ${name}` : `FAIL ${name}: ${detail}`);
}

function describe(grammar, text) {
  return paint(grammar, text)
    .filter((t) => t.text.trim() && !/^(source|meta)\./.test(t.scopes.at(-1)))
    .map((t) => `${t.line}:${t.column} ${t.text.length} ${t.scopes.at(-1)} ${t.text}\n`)
    .join("");
}

function difference(want, now) {
  const a = want.split("\n"), b = now.split("\n");
  const at = a.findIndex((line, i) => line !== b[i]);
  return `expected "${a[at]}", got "${b[at]}"`;
}

async function corpus() {
  const names = execFileSync("git", ["ls-files", "-z", "*.rux", "*.rul"], { cwd: ROOT, maxBuffer: 1 << 26 })
    .toString().split("\0").filter(Boolean)
    .sort((a, b) => statSync(path.join(ROOT, b)).size - statSync(path.join(ROOT, a)).size);
  const shards = Array.from({ length: Math.max(1, Math.min(8, availableParallelism() >> 1)) }, () => ({ size: 0, names: [] }));
  for (const name of names) {
    const shard = shards.reduce((a, b) => (b.size < a.size ? b : a));
    shard.size += statSync(path.join(ROOT, name)).size + 2000;
    shard.names.push(name);
  }
  const results = await Promise.all(shards.map(({ names: workerData }) => new Promise((resolve, reject) => {
    new Worker(new URL("./corpus_worker.mjs", import.meta.url), { workerData }).on("message", resolve).on("error", reject);
  })));
  const sum = (key) => results.reduce((n, r) => n + r[key], 0);
  const wrong = results.flatMap((r) => r.wrong), skipped = results.flatMap((r) => r.skipped);
  const ruxWrong = wrong.filter((w) => w.includes(".rux:")), rulWrong = wrong.filter((w) => w.includes(".rul:"));
  check(`the Rux grammar splits ${sum("rux")} files (${sum("tokens")} tokens) as rux --tokens does`,
    !ruxWrong.length && sum("rux") > 2000, `${ruxWrong.length} files\n${ruxWrong.slice(0, 12).join("\n")}`);
  check(`rux splits all but ${skipped.length} files`, skipped.length === 1, skipped.join(" "));
  check(`the first word of ${sum("lines")} lines in ${sum("rul")} valid Rul files is a directive, an opcode or a name`,
    !rulWrong.length && sum("rul") > 500, `${rulWrong.length} files\n${rulWrong.slice(0, 12).join("\n")}`);
}

let painters;
try {
  painters = await grammars();
} catch (error) {
  check("the grammars load", false, error.message);
}
if (painters) {
  const bless = process.argv[2] === "--bless" ? process.argv.slice(3) : [];
  for (const file of readdirSync(SAMPLES).filter((f) => /\.ru[lx]$/.test(f)).sort()) {
    const expected = path.join(SAMPLES, `${file}.scopes`);
    const now = describe(painters[file.slice(-3)], readFileSync(path.join(SAMPLES, file), "utf8"));
    if (bless.includes(file)) writeFileSync(expected, now);
    const want = existsSync(expected) ? readFileSync(expected, "utf8") : "";
    check(`scopes of ${file}`, now && now === want, difference(want, now));
  }
  if (!bless.length) await corpus();
}
console.log(`editor scopes: pass=${passed} fail=${failed}`);
process.exitCode = failed ? 1 : 0;
