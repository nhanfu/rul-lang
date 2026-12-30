// examples/checklist/web/headless.js: the page without a browser, for the screen test: the same wasi.js and term.js,
// keys from stdin, and the final screen written back as cursor moves and text (what screen.py reads).
// usage: node headless.js app.wasm < keys
'use strict';
const fs = require('fs');
const { run } = require('./wasi.js');
const { Term } = require('./term.js');

const keys = fs.readFileSync(0);
let at = 0;
const term = new Term(40, 12);
const code = run(new WebAssembly.Module(fs.readFileSync(process.argv[2])), {
  write: (chunk) => term.write(chunk),
  read: (max) => {
    const got = keys.subarray(at, at + Math.min(max, 1));
    at += got.length;
    return got;
  },
});
process.stdout.write(term.lines().map((line, y) => `\x1b[${y + 1};1H${line}`).join(''));
process.exitCode = code;
