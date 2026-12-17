// selfhost/wasm/run.js: runs a module from selfhost/wasm.rul with minimal WASI preview1 imports.
// Usage: node run.js prog.wasm [--result]; --result prints `Output_i64=<n>` for the i64 result of `main`.
'use strict';
const fs = require('fs');

class Exit { constructor(code) { this.code = code; } }

const file = process.argv[2];
const showResult = process.argv.includes('--result');
let memory = null;
const u8 = () => new Uint8Array(memory.buffer);
const dv = () => new DataView(memory.buffer);

const wasi = {
  proc_exit: (code) => { throw new Exit(code); },
  fd_write: (fd, iovs, iovsLen, nwrittenPtr) => {
    let total = 0;
    for (let i = 0; i < iovsLen; i++) {
      const p = dv().getUint32(iovs + 8 * i, true);
      const n = dv().getUint32(iovs + 8 * i + 4, true);
      fs.writeSync(fd, Buffer.from(u8().subarray(p, p + n)));
      total += n;
    }
    dv().setUint32(nwrittenPtr, total, true);
    return 0;
  },
  fd_read: (fd, iovs, iovsLen, nreadPtr) => {
    let total = 0;
    for (let i = 0; i < iovsLen; i++) {
      const p = dv().getUint32(iovs + 8 * i, true);
      const n = dv().getUint32(iovs + 8 * i + 4, true);
      const got = fs.readSync(fd, Buffer.from(memory.buffer, p, n), 0, n, null);
      total += got;
      if (got < n) break;
    }
    dv().setUint32(nreadPtr, total, true);
    return 0;
  },
  args_sizes_get: (countPtr, sizePtr) => { dv().setUint32(countPtr, 0, true); dv().setUint32(sizePtr, 0, true); return 0; },
  args_get: () => 0,
  environ_sizes_get: (countPtr, sizePtr) => { dv().setUint32(countPtr, 0, true); dv().setUint32(sizePtr, 0, true); return 0; },
  environ_get: () => 0,
};

const mod = new WebAssembly.Module(fs.readFileSync(file));
const inst = new WebAssembly.Instance(mod, { wasi_snapshot_preview1: wasi });
memory = inst.exports.memory;
let code = 0;
try {
  const r = inst.exports.main();
  if (showResult) fs.writeSync(1, `Output_i64=${BigInt.asIntN(64, r)}\n`);
} catch (e) {
  if (e instanceof Exit) code = e.code;
  else { fs.writeSync(2, `trap: ${e.message}\n`); code = 125; }
}
process.exitCode = code;
