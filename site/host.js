// rux/wasm/web/host.js: runs a module from rux/wasm/wasm.rux in a browser (or node): the WASI preview1
// imports the module uses, with the standard input, the arguments and a file system held in memory.
// No imports, no DOM: only WebAssembly, TextEncoder, Uint8Array and BigInt.
//
//   const r = await ruxRun(bytes, { args: ['a'], stdin: 'text', files: { 'in.txt': 'hello' } });
//   r.code (exit code), r.stdout and r.stderr (Uint8Array), r.files (Map: name -> Uint8Array),
//   r.result (BigInt, what `main` returned, or undefined when the program ended with sys_exit)
(function (root) {
  'use strict';

  const E = { OK: 0, ACCES: 2, BADF: 8, EXIST: 20, INVAL: 28, ISDIR: 31, NOENT: 44, NOTDIR: 54, NOTCAPABLE: 76 };
  const FDR = 2n, FDW = 64n;       // the rights bits of path_open: read, write
  const DIR = 3, FILE = 4;         // WASI file types

  class Exit {
    constructor(code) { this.code = code; }
  }

  const bytesOf = (v) => (typeof v === 'string' ? new TextEncoder().encode(v) : Uint8Array.from(v));

  // the bytes written to one stream or file, grown as needed
  class Sink {
    constructor(initial) {
      this.buf = new Uint8Array(Math.max(64, initial ? initial.length : 0));
      this.len = 0;
      if (initial) this.write(0, initial);
    }
    write(pos, data) {
      const end = pos + data.length;
      if (end > this.buf.length) {
        const next = new Uint8Array(Math.max(end, this.buf.length * 2));
        next.set(this.buf.subarray(0, this.len));
        this.buf = next;
      }
      this.buf.set(data, pos);
      if (end > this.len) this.len = end;
    }
    bytes() { return this.buf.slice(0, this.len); }
  }

  // the name of a path below the preopened directory: '.' and empty parts are dropped; null when it leaves it
  function normal(path) {
    if (path.startsWith('/')) return null;
    const out = [];
    for (const part of path.split('/')) {
      if (part === '' || part === '.') continue;
      if (part === '..') {
        if (out.length === 0) return null;
        out.pop();
      } else out.push(part);
    }
    return out.join('/');
  }

  function makeFs(files) {
    const map = new Map();
    for (const [name, data] of Object.entries(files || {})) {
      const n = normal(name);
      if (n) map.set(n, new Sink(bytesOf(data)));
    }
    return map;
  }

  async function ruxRun(bytes, options) {
    const opt = options || {};
    const argv = ['prog', ...(opt.args || [])].map((s) => bytesOf(s + '\0'));
    const stdin = bytesOf(opt.stdin || '');
    const limit = opt.maxOutput || 1 << 20;   // a program in a page must not fill the memory
    const out = new Sink(), err = new Sink();
    const fs = makeFs(opt.files);
    const open = new Map();                   // fd -> { name, pos, read, write, append }
    let stdinPos = 0;
    let nextFd = 4;                           // 3 is the preopened directory
    let memory = null;
    const u8 = () => new Uint8Array(memory.buffer);
    const dv = () => new DataView(memory.buffer);
    const text = (ptr, len) => String.fromCharCode(...u8().subarray(ptr, ptr + len));
    const isDir = (name) => name === '' || [...fs.keys()].some((k) => k.startsWith(name + '/'));
    const iovecs = (iovs, n) => {
      const list = [];
      for (let i = 0; i < n; i++) {
        list.push([dv().getUint32(iovs + 8 * i, true), dv().getUint32(iovs + 8 * i + 4, true)]);
      }
      return list;
    };
    const put = (buf, type, size, ino) => {
      const d = dv();
      const now = BigInt(Date.now()) * 1000000n;   // the files of a page have no older times
      const words = [1n, BigInt(ino), BigInt(type), 1n, BigInt(size), now, now, now];
      words.forEach((w, i) => d.setBigUint64(buf + 8 * i, w, true));
    };
    const ino = (name) => 2 + [...fs.keys()].indexOf(name);

    const wasi = {
      proc_exit: (code) => { throw new Exit(code); },
      fd_write: (fd, iovs, iovsLen, nwritten) => {
        let total = 0;
        const file = open.get(fd);
        const sink = fd === 1 ? out : fd === 2 ? err : file && file.write ? fs.get(file.name) : null;
        if (!sink) { dv().setUint32(nwritten, 0, true); return E.BADF; }
        for (const [p, n] of iovecs(iovs, iovsLen)) {
          const data = u8().slice(p, p + n);
          if (sink.len + n > limit) throw new Exit(-1);
          if (file && sink !== out && sink !== err) {
            if (file.append) file.pos = sink.len;
            sink.write(file.pos, data);
            file.pos += n;
          } else sink.write(sink.len, data);
          total += n;
        }
        dv().setUint32(nwritten, total, true);
        return E.OK;
      },
      fd_read: (fd, iovs, iovsLen, nread) => {
        const file = open.get(fd);
        if (fd !== 0 && !(file && file.read)) { dv().setUint32(nread, 0, true); return E.BADF; }
        let total = 0;
        for (const [p, n] of iovecs(iovs, iovsLen)) {
          const from = fd === 0 ? stdin : fs.get(file.name).bytes();
          const pos = fd === 0 ? stdinPos : file.pos;
          const got = from.subarray(pos, pos + n);
          u8().set(got, p);
          if (fd === 0) stdinPos += got.length;
          else file.pos += got.length;
          total += got.length;
          if (got.length < n) break;
        }
        dv().setUint32(nread, total, true);
        return E.OK;
      },
      fd_close: (fd) => (open.delete(fd) ? E.OK : E.BADF),
      path_open: (dirfd, lookup, pathPtr, pathLen, oflags, rights, inherit, fdflags, fdOut) => {
        if (dirfd !== 3) return E.BADF;
        const name = normal(text(pathPtr, pathLen));
        if (name === null) return E.NOTCAPABLE;
        const r = BigInt.asUintN(64, rights);
        const read = (r & FDR) !== 0n, write = (r & FDW) !== 0n;
        if (isDir(name)) {
          if (write || (oflags & 1)) return E.ISDIR;
          return E.ACCES;
        }
        if (oflags & 2) return fs.has(name) ? E.NOTDIR : E.NOENT;
        const slash = name.lastIndexOf('/');
        if (slash >= 0 && !isDir(name.slice(0, slash))) return E.NOENT;
        if (fs.has(name)) {
          if (oflags & 4) return E.EXIST;
          if (oflags & 8) fs.set(name, new Sink());
        } else {
          if (!(oflags & 1)) return E.NOENT;
          fs.set(name, new Sink());
        }
        const fd = nextFd++;
        open.set(fd, { name, pos: 0, read: read || !write, write, append: (fdflags & 1) !== 0 });
        dv().setUint32(fdOut, fd, true);
        return E.OK;
      },
      path_filestat_get: (dirfd, lookup, pathPtr, pathLen, buf) => {
        if (dirfd !== 3) return E.BADF;
        const name = normal(text(pathPtr, pathLen));
        if (name === null) return E.NOTCAPABLE;
        if (fs.has(name)) put(buf, FILE, fs.get(name).len, ino(name));
        else if (isDir(name)) put(buf, DIR, 0, 1);
        else return E.NOENT;
        return E.OK;
      },
      fd_filestat_get: (fd, buf) => {
        const file = open.get(fd);
        if (!file) return E.BADF;
        put(buf, FILE, fs.get(file.name).len, ino(file.name));
        return E.OK;
      },
      args_sizes_get: (count, size) => {
        dv().setUint32(count, argv.length, true);
        dv().setUint32(size, argv.reduce((n, a) => n + a.length, 0), true);
        return E.OK;
      },
      args_get: (argvPtr, bufPtr) => {
        let off = bufPtr;
        argv.forEach((a, i) => {
          dv().setUint32(argvPtr + 4 * i, off, true);
          u8().set(a, off);
          off += a.length;
        });
        return E.OK;
      },
      environ_sizes_get: (count, size) => { dv().setUint32(count, 0, true); dv().setUint32(size, 0, true); return E.OK; },
      environ_get: () => E.OK,
      clock_time_get: (id, precision, timePtr) => {
        let ns;
        if (id === 0) ns = BigInt(Date.now()) * 1000000n;
        else if (id === 1) ns = BigInt(Math.round((root.performance ? root.performance.now() : Date.now()) * 1e6));
        else return E.INVAL;
        dv().setBigUint64(timePtr, ns, true);
        return E.OK;
      },
    };

    const done = (code, result) => ({
      code, result, stdout: out.bytes(), stderr: err.bytes(),
      files: new Map([...fs].map(([name, sink]) => [name, sink.bytes()])),
    });
    const { instance } = await WebAssembly.instantiate(bytes, { wasi_snapshot_preview1: wasi });
    memory = instance.exports.memory;
    try {
      const result = instance.exports.main();
      return done(0, result);
    } catch (e) {
      if (e instanceof Exit) return done(e.code);
      // a wasm trap (unreachable, stack overflow): what a native program gets as a signal
      err.write(err.len, bytesOf(String(e && e.message ? e.message : e) + '\n'));
      return done(134);
    }
  }

  root.ruxRun = ruxRun;
  if (typeof module !== 'undefined' && module.exports) module.exports = { ruxRun };
})(typeof globalThis !== 'undefined' ? globalThis : this);
