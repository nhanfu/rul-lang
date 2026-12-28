// examples/checklist/web/wasi.js: the WASI preview1 functions that a module of rux/wasm/wasm.rux imports, for a
// program that only reads keys and writes its screen. `host.read(max)` returns at least one byte, or none at the end
// of input, and may block; `host.write(bytes)` takes what the program writes. Files are not available.
'use strict';

class Exit {
  constructor(code) { this.code = code; }
}

function run(wasmModule, host) {
  let memory = null;
  const u8 = () => new Uint8Array(memory.buffer);
  const dv = () => new DataView(memory.buffer);
  const BADF = 8;
  const INVAL = 28;
  const NOTCAPABLE = 76;
  const name = new TextEncoder().encode('app\0');
  const wasi = {
    proc_exit: (code) => { throw new Exit(code); },
    fd_write: (fd, iovs, iovsLen, nwritten) => {
      if (fd !== 1 && fd !== 2) return BADF;
      let total = 0;
      for (let i = 0; i < iovsLen; i++) {
        const p = dv().getUint32(iovs + 8 * i, true);
        const n = dv().getUint32(iovs + 8 * i + 4, true);
        if (fd === 1) host.write(u8().slice(p, p + n));
        total += n;
      }
      dv().setUint32(nwritten, total, true);
      return 0;
    },
    fd_read: (fd, iovs, iovsLen, nread) => {
      if (fd !== 0) return BADF;
      let total = 0;
      if (iovsLen > 0) {
        const p = dv().getUint32(iovs, true);
        const got = host.read(dv().getUint32(iovs + 4, true));
        u8().set(got, p);
        total = got.length;
      }
      dv().setUint32(nread, total, true);
      return 0;
    },
    args_sizes_get: (count, size) => { dv().setUint32(count, 1, true); dv().setUint32(size, name.length, true); return 0; },
    args_get: (argv, buf) => { dv().setUint32(argv, buf, true); u8().set(name, buf); return 0; },
    clock_time_get: (id, precision, time) => {
      if (id !== 0 && id !== 1) return INVAL;
      dv().setBigUint64(time, BigInt(Date.now()) * 1000000n, true);
      return 0;
    },
    path_open: () => NOTCAPABLE,
    fd_close: () => BADF,
  };
  const instance = new WebAssembly.Instance(wasmModule, { wasi_snapshot_preview1: wasi });
  memory = instance.exports.memory;
  try {
    instance.exports.main();
    return 0;
  } catch (e) {
    if (e instanceof Exit) return e.code;
    throw e;
  }
}

if (typeof module !== 'undefined') module.exports = { run };
