// rux/wasm/web/run_host.js: runs a module through host.js under node, for check_wasm.sh: the same imports as in
// a page. Usage: node run_host.js prog.wasm [-- arg...]; stdin is read whole.
'use strict';
const fs = require('fs');
const { ruxRun } = require('./host.js');

const sep = process.argv.indexOf('--');
const args = sep >= 0 ? process.argv.slice(sep + 1) : [];
let stdin = new Uint8Array(0);
try { stdin = fs.readFileSync(0); } catch (e) { /* no stdin */ }

ruxRun(fs.readFileSync(process.argv[2]), { args, stdin }).then((r) => {
  process.stdout.write(Buffer.from(r.stdout));
  process.stderr.write(Buffer.from(r.stderr));
  process.exitCode = r.code;
});
