// rux/wasm/run.js: runs a module from rux/wasm/wasm.rux with minimal WASI preview1 imports.
// Usage: node run.js prog.wasm [--result] [-- arg...]
// --result prints `Output_i64=<n>` for the i64 result of `main`. The arguments after `--` are the
// program arguments (argv[0] is the program name). Fd 3 is the preopened current directory.
'use strict';
const fs = require('fs');

class Exit { constructor(code) { this.code = code; } }

const sep = process.argv.indexOf('--');
const file = process.argv[2];
const showResult = process.argv.includes('--result');
const progArgs = sep >= 0 ? process.argv.slice(sep + 1) : [];
const argv = ['prog', ...progArgs].map((s) => Buffer.from(s + '\0'));
let memory = null;
const u8 = () => new Uint8Array(memory.buffer);
const dv = () => new DataView(memory.buffer);

// WASI errno values used below (preview1)
const E = { OK: 0, BADF: 8, EXIST: 20, INVAL: 28, IO: 29, ISDIR: 31, NOENT: 44, NOTDIR: 54, ACCES: 2, PERM: 63 };
const errnoOf = (e) => ({ ENOENT: E.NOENT, EACCES: E.ACCES, EEXIST: E.EXIST, EISDIR: E.ISDIR,
  ENOTDIR: E.NOTDIR, EBADF: E.BADF, EINVAL: E.INVAL, EPERM: E.PERM })[e && e.code] || E.IO;

// the WASI preview1 filestat struct: dev, ino, filetype, nlink, size, atim, mtim, ctim (64 bytes)
const putStat = (buf, s) => {
  const type = s.isBlockDevice() ? 1 : s.isCharacterDevice() ? 2 : s.isDirectory() ? 3 : s.isFile() ? 4
    : s.isSocket() ? 6 : s.isSymbolicLink() ? 7 : 0;
  dv().setBigUint64(buf, BigInt.asUintN(64, s.dev), true);
  dv().setBigUint64(buf + 8, BigInt.asUintN(64, s.ino), true);
  dv().setBigUint64(buf + 16, BigInt(type), true);
  dv().setBigUint64(buf + 24, s.nlink, true);
  dv().setBigUint64(buf + 32, s.size, true);
  dv().setBigUint64(buf + 40, s.atimeNs, true);
  dv().setBigUint64(buf + 48, s.mtimeNs, true);
  dv().setBigUint64(buf + 56, s.ctimeNs, true);
};

// WASI fd -> node fd; the numbers handed out start at 4 (3 is the preopen)
const files = new Map();
let nextFd = 4;

const wasi = {
  proc_exit: (code) => { throw new Exit(code); },
  fd_write: (fd, iovs, iovsLen, nwrittenPtr) => {
    let total = 0;
    const nfd = fd === 1 || fd === 2 ? fd : files.get(fd);
    if (nfd === undefined) { dv().setUint32(nwrittenPtr, 0, true); return E.BADF; }
    for (let i = 0; i < iovsLen; i++) {
      const p = dv().getUint32(iovs + 8 * i, true);
      const n = dv().getUint32(iovs + 8 * i + 4, true);
      fs.writeSync(nfd, Buffer.from(u8().subarray(p, p + n)));
      total += n;
    }
    dv().setUint32(nwrittenPtr, total, true);
    return E.OK;
  },
  fd_read: (fd, iovs, iovsLen, nreadPtr) => {
    const nfd = fd === 0 ? 0 : files.get(fd);
    if (nfd === undefined) { dv().setUint32(nreadPtr, 0, true); return E.BADF; }
    let total = 0;
    for (let i = 0; i < iovsLen; i++) {
      const p = dv().getUint32(iovs + 8 * i, true);
      const n = dv().getUint32(iovs + 8 * i + 4, true);
      const got = fs.readSync(nfd, Buffer.from(memory.buffer, p, n), 0, n, null);
      total += got;
      if (got < n) break;
    }
    dv().setUint32(nreadPtr, total, true);
    return E.OK;
  },
  fd_close: (fd) => {
    const nfd = files.get(fd);
    if (nfd === undefined) return E.BADF;
    files.delete(fd);
    fs.closeSync(nfd);
    return E.OK;
  },
  path_open: (dirfd, dirflags, pathPtr, pathLen, oflags, rightsBase, rightsInh, fdflags, fdOutPtr) => {
    if (dirfd !== 3) return E.BADF;
    const path = Buffer.from(memory.buffer, pathPtr, pathLen).toString('latin1');
    const rights = BigInt.asUintN(64, rightsBase);
    const read = (rights & 2n) !== 0n;
    const write = (rights & 64n) !== 0n;
    let flags = read && write ? fs.constants.O_RDWR : write ? fs.constants.O_WRONLY : fs.constants.O_RDONLY;
    if (oflags & 1) flags |= fs.constants.O_CREAT;
    if (oflags & 2) flags |= fs.constants.O_DIRECTORY;
    if (oflags & 4) flags |= fs.constants.O_EXCL;
    if (oflags & 8) flags |= fs.constants.O_TRUNC;
    if (fdflags & 1) flags |= fs.constants.O_APPEND;
    if (fdflags & 4) flags |= fs.constants.O_NONBLOCK;
    try {
      const nfd = fs.openSync(path, flags, 0o666);
      const wfd = nextFd++;
      files.set(wfd, nfd);
      dv().setUint32(fdOutPtr, wfd, true);
      return E.OK;
    } catch (e) {
      return errnoOf(e);
    }
  },
  path_filestat_get: (dirfd, lookup, pathPtr, pathLen, buf) => {
    if (dirfd !== 3) return E.BADF;
    const path = Buffer.from(memory.buffer, pathPtr, pathLen).toString('latin1');
    try {
      putStat(buf, (lookup & 1) ? fs.statSync(path, { bigint: true }) : fs.lstatSync(path, { bigint: true }));
      return E.OK;
    } catch (e) {
      return errnoOf(e);
    }
  },
  fd_filestat_get: (fd, buf) => {
    const nfd = files.get(fd);
    if (nfd === undefined) return E.BADF;
    try {
      putStat(buf, fs.fstatSync(nfd, { bigint: true }));
      return E.OK;
    } catch (e) {
      return errnoOf(e);
    }
  },
  args_sizes_get: (countPtr, sizePtr) => {
    dv().setUint32(countPtr, argv.length, true);
    dv().setUint32(sizePtr, argv.reduce((n, a) => n + a.length, 0), true);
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
  environ_sizes_get: (countPtr, sizePtr) => { dv().setUint32(countPtr, 0, true); dv().setUint32(sizePtr, 0, true); return E.OK; },
  environ_get: () => E.OK,
  clock_time_get: (id, precision, timePtr) => {
    let ns;
    if (id === 0) ns = BigInt(Date.now()) * 1000000n;
    else if (id === 1) ns = process.hrtime.bigint();
    else return E.INVAL;
    dv().setBigUint64(timePtr, ns, true);
    return E.OK;
  },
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
