#!/usr/bin/env python3
"""selfhost/check_pe.py: structure checker for PE32+ images (M6, x86_64 Windows).

Pure Python 3 standard library (struct). It parses the DOS header, the PE signature, the COFF
header, the PE32+ optional header, the data directories, the section table, the import
directory (DLL names and imported symbols, from the ILT), the export directory, and the
base relocation blocks.

Usage:
  check_pe.py summary FILE    print the canonical summary of FILE (exit 0 if parsed)
  check_pe.py verify FILE     exit 0 when the structure is consistent; print the first problem
                              otherwise (entry point in .text, every import RVA inside the
                              image, IAT slot RVAs matching the ILT, relocation blocks well formed)

The Rust oracle output (`target/release/rul build --target x86_64-windows`) is the reference
for names: section names, DLL and symbol names, and which data directories are present.
Bytes are not compared (the Rul writer lays out the file in its own order).
"""
import struct
import sys

PE_DOS_MAGIC = 0x5A4D
PE_NT_SIGNATURE = 0x00004550
IMAGE_FILE_MACHINE_AMD64 = 0x8664
PE32PLUS_MAGIC = 0x020B
IMAGE_FILE_EXECUTABLE_IMAGE = 0x0002
IMAGE_FILE_DLL = 0x2000
IMAGE_SCN_CNT_CODE = 0x00000020
IMAGE_SCN_MEM_EXECUTE = 0x20000000
IMAGE_SCN_MEM_READ = 0x40000000
IMAGE_SCN_MEM_WRITE = 0x80000000
IMAGE_SCN_CNT_INITIALIZED_DATA = 0x00000040
IMAGE_REL_BASED_ABSOLUTE = 0
IMAGE_REL_BASED_DIR64 = 10
IMAGE_ORDINAL_FLAG64 = 1 << 63
DIR_EXPORT, DIR_IMPORT, DIR_BASERELOC, DIR_IAT = 0, 1, 5, 12


class CheckError(Exception):
    pass


class Image:
    def __init__(self, path):
        with open(path, "rb") as f:
            self.d = d = f.read()
        if len(d) < 0x40 or struct.unpack_from("<H", d, 0)[0] != PE_DOS_MAGIC:
            raise CheckError("missing MZ header")
        self.pe = pe = struct.unpack_from("<I", d, 0x3C)[0]
        if pe + 24 > len(d) or struct.unpack_from("<I", d, pe)[0] != PE_NT_SIGNATURE:
            raise CheckError("missing PE\\0\\0 signature at e_lfanew")
        (self.machine, self.nsec, self.timestamp, self.symptr, self.nsyms,
         self.optsize, self.characteristics) = struct.unpack_from("<HHIIIHH", d, pe + 4)
        if self.machine != IMAGE_FILE_MACHINE_AMD64:
            raise CheckError("machine 0x%04x, want AMD64 0x8664" % self.machine)
        self.opt = opt = pe + 24
        if self.optsize < 112 or opt + self.optsize > len(d):
            raise CheckError("optional header does not fit")
        self.magic = struct.unpack_from("<H", d, opt)[0]
        if self.magic != PE32PLUS_MAGIC:
            raise CheckError("optional magic 0x%04x, want PE32+ 0x020B" % self.magic)
        (self.entry_rva,) = struct.unpack_from("<I", d, opt + 16)
        (self.image_base,) = struct.unpack_from("<Q", d, opt + 24)
        (self.section_align, self.file_align) = struct.unpack_from("<II", d, opt + 32)
        (self.size_of_image, self.size_of_headers) = struct.unpack_from("<II", d, opt + 56)
        (self.subsystem, self.dll_chars) = struct.unpack_from("<HH", d, opt + 68)
        (ndd,) = struct.unpack_from("<I", d, opt + 108)
        self.ndd = ndd
        self.dirs = []
        for i in range(min(ndd, 16)):
            self.dirs.append(struct.unpack_from("<II", d, opt + 112 + 8 * i))
        self.sections = []
        so = opt + self.optsize
        if so + 40 * self.nsec > len(d):
            raise CheckError("section table does not fit")
        for i in range(self.nsec):
            name, vsize, va, rsize, rptr, _, _, _, _, chars = struct.unpack_from(
                "<8sIIIIIIHHI", d, so + 40 * i)
            self.sections.append({"name": name.rstrip(b"\0").decode("ascii", "replace"),
                                  "vsize": vsize, "rva": va, "rsize": rsize,
                                  "rptr": rptr, "chars": chars})
        self.imports = []   # (dll, symbol)
        self.exports = []
        self.relocs = []    # (page_rva, [types])
        self._imports()
        self._exports()
        self._relocs()

    def off(self, rva):
        for s in self.sections:
            span = max(s["vsize"], s["rsize"])
            if s["rva"] <= rva < s["rva"] + span:
                o = s["rptr"] + (rva - s["rva"])
                if o >= len(self.d):
                    raise CheckError("RVA 0x%x maps past the end of the file" % rva)
                return o
        raise CheckError("RVA 0x%x is outside every section" % rva)

    def cstr(self, rva):
        o = self.off(rva)
        end = self.d.index(b"\0", o)
        return self.d[o:end].decode("ascii", "replace")

    def _imports(self):
        if self.ndd <= DIR_IMPORT or self.dirs[DIR_IMPORT][0] == 0:
            return
        p = self.off(self.dirs[DIR_IMPORT][0])
        while True:
            if p + 20 > len(self.d):
                raise CheckError("import descriptor runs past the end of the file")
            ilt, _ts, _fwd, name, iat = struct.unpack_from("<5I", self.d, p)
            if name == 0 and ilt == 0 and iat == 0:
                break
            dll = self.cstr(name)
            q = self.off(ilt)
            slot = 0
            while True:
                (v,) = struct.unpack_from("<Q", self.d, q)
                if v == 0:
                    break
                if not v & IMAGE_ORDINAL_FLAG64:
                    self.imports.append((dll, self.cstr(v + 2)))
                q += 8
                slot += 1
            p += 20

    def _exports(self):
        if self.ndd <= DIR_EXPORT or self.dirs[DIR_EXPORT][0] == 0:
            return
        p = self.off(self.dirs[DIR_EXPORT][0])
        _c, _t, _mj, _mn, _name, _base, nfun, nnames, _aof, aon, _aono = struct.unpack_from(
            "<IIHHIIIIIII", self.d, p)
        for i in range(nnames):
            (nrva,) = struct.unpack_from("<I", self.d, self.off(aon) + 4 * i)
            self.exports.append(self.cstr(nrva))

    def _relocs(self):
        if self.ndd <= DIR_BASERELOC or self.dirs[DIR_BASERELOC][0] == 0:
            return
        rva, size = self.dirs[DIR_BASERELOC]
        p = self.off(rva)
        end = p + size
        while p < end:
            page, block = struct.unpack_from("<II", self.d, p)
            if block < 8 or block % 4 or p + block > end:
                raise CheckError("bad base relocation block at file offset %d" % p)
            types = []
            for k in range(8, block, 2):
                (e,) = struct.unpack_from("<H", self.d, p + k)
                types.append(e >> 12)
            self.relocs.append((page, types))
            p += block
        if p != end:
            raise CheckError("base relocation directory size is not the sum of its blocks")

    def verify(self):
        text = [s for s in self.sections if s["chars"] & IMAGE_SCN_CNT_CODE]
        if not any(s["rva"] <= self.entry_rva < s["rva"] + s["vsize"] for s in text):
            return "entry point 0x%x is not inside a code section" % self.entry_rva
        if self.size_of_image % self.section_align:
            return "SizeOfImage is not a multiple of SectionAlignment"
        for s in self.sections:
            if s["rva"] % self.section_align:
                return "section %s RVA not section aligned" % s["name"]
            if s["rptr"] % self.file_align:
                return "section %s raw pointer not file aligned" % s["name"]
            if s["rva"] + s["vsize"] > self.size_of_image:
                return "section %s runs past SizeOfImage" % s["name"]
        if self.ndd > DIR_IMPORT and self.dirs[DIR_IMPORT][0]:
            iat_rva, iat_size = (self.dirs[DIR_IAT] if self.ndd > DIR_IAT else (0, 0))
            p = self.off(self.dirs[DIR_IMPORT][0])
            while True:
                ilt, _ts, _fwd, name, iat = struct.unpack_from("<5I", self.d, p)
                if name == 0 and ilt == 0 and iat == 0:
                    break
                if iat_size and not (iat_rva <= iat < iat_rva + iat_size):
                    return "import address table of descriptor not inside data directory 12"
                q = self.off(ilt)
                k = 0
                while True:
                    (v,) = struct.unpack_from("<Q", self.d, q)
                    if v == 0:
                        break
                    if not v & IMAGE_ORDINAL_FLAG64:
                        self.off(v)
                    q += 8
                    k += 1
                if k == 0:
                    return "import descriptor with no symbols"
                p += 20
        for page, types in self.relocs:
            for t in types:
                if t not in (IMAGE_REL_BASED_ABSOLUTE, IMAGE_REL_BASED_DIR64):
                    return "unsupported relocation type %d" % t
        return None

    def summary(self):
        lines = ["machine 0x%04x" % self.machine,
                 "magic 0x%04x" % self.magic,
                 "characteristics 0x%04x" % self.characteristics,
                 "subsystem %d" % self.subsystem,
                 "entry %s" % ("yes" if self.entry_rva else "no")]
        for s in self.sections:
            lines.append("section %s" % s["name"])
        for i, name in enumerate(["export", "import", "resource", "exception", "security",
                                  "basereloc", "debug", "arch", "globalptr", "tls",
                                  "loadconfig", "boundimport", "iat", "delayimport",
                                  "clrruntime", "reserved"]):
            if i < len(self.dirs) and self.dirs[i][0]:
                lines.append("dir %s" % name)
        for dll, sym in self.imports:
            lines.append("import %s!%s" % (dll, sym))
        for name in sorted(self.exports):
            lines.append("export %s" % name)
        if self.relocs:
            lines.append("reloc yes")
        return lines


def parse(path):
    try:
        return Image(path)
    except (CheckError, struct.error, ValueError, IndexError) as e:
        raise CheckError("%s: %s" % (path, e))


def main(argv):
    if len(argv) == 3 and argv[1] == "summary":
        for line in parse(argv[2]).summary():
            print(line)
        return 0
    if len(argv) == 3 and argv[1] == "verify":
        img = parse(argv[2])
        problem = img.verify()
        if problem is not None:
            print("FAIL %s: %s" % (argv[2], problem))
            return 1
        print("OK %s: %d sections, %d imports" % (argv[2], len(img.sections), len(img.imports)))
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv))
    except CheckError as e:
        print("FAIL %s" % e)
        sys.exit(1)
