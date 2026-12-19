#!/usr/bin/env python3
"""selfhost/check_macho.py: structure checker for Mach-O 64 images (M5, AArch64 macOS).

Pure Python 3 standard library (struct, hashlib). It parses the header, the load commands,
the segments and sections, the libSystem dylib list, the dyld bind info (imports), the export
trie, and the ad-hoc code signature (SuperBlob, CodeDirectory, SHA-256 of every code page).

Usage:
  check_macho.py summary FILE          print the canonical summary of FILE (exit 0 if parsed)
  check_macho.py compare ORACLE OUT    exit 0 when OUT has the same sections, dylibs, imports and
                                       exports as ORACLE (the Rust oracle output), a valid
                                       code signature, and the same cputype, filetype and flags
  check_macho.py verify FILE           exit 0 when the image parses, its code signature hashes
                                       match, every B/BL in __text reaches code inside __text
                                       (not itself) and every libSystem call is bound; print the
                                       first problem otherwise

The Rust oracle output (`target/release/rul build --target aarch64-macos`) is the reference.
Only names and structure are compared. Bytes are not compared (the Rul writer lays out the
file in its own order).
"""
import hashlib
import struct
import sys

MH_MAGIC_64 = 0xFEEDFACF
CPU_TYPE_ARM64 = 0x0100000C
MH_EXECUTE = 2
MH_DYLIB = 6

LC_SEGMENT_64 = 0x19
LC_SYMTAB = 0x02
LC_DYSYMTAB = 0x0B
LC_LOAD_DYLIB = 0x0C
LC_ID_DYLIB = 0x0D
LC_LOAD_DYLINKER = 0x0E
LC_UUID = 0x1B
LC_RPATH = 0x8000001C
LC_CODE_SIGNATURE = 0x1D
LC_DYLD_INFO_ONLY = 0x80000022
LC_DYLD_INFO = 0x22
LC_MAIN = 0x80000028
LC_BUILD_VERSION = 0x32
LC_DYLD_CHAINED_FIXUPS = 0x80000034
LC_DYLD_EXPORTS_TRIE = 0x80000033

CSMAGIC_EMBEDDED_SIGNATURE = 0xFADE0CC0
CSMAGIC_CODEDIRECTORY = 0xFADE0C02
CSSLOT_CODEDIRECTORY = 0


class CheckError(Exception):
    pass


def cstr(data, off):
    end = data.index(b"\0", off)
    return data[off:end].decode("utf-8", "replace")


def uleb(data, off):
    result = 0
    shift = 0
    while True:
        if off >= len(data):
            raise CheckError("uleb128 runs past the end of the bind or export data")
        b = data[off]
        off += 1
        result |= (b & 0x7F) << shift
        shift += 7
        if not (b & 0x80):
            return result, off


def parse_bind(data, slots=None):
    """Return the list of (dylib_ordinal, symbol, bind_type) from a bind opcode stream.
    When `slots` is a dict, it is filled with {segment offset of each bound pointer: symbol}."""
    imports = []
    ordinal = 0
    sym = None
    btype = 0
    off = 0
    seg_off = 0
    while off < len(data):
        op = data[off]
        off += 1
        opcode = op & 0xF0
        imm = op & 0x0F
        if opcode == 0x00:  # BIND_OPCODE_DONE
            break
        elif opcode == 0x10:  # SET_DYLIB_ORDINAL_IMM
            ordinal = imm
        elif opcode == 0x20:  # SET_DYLIB_ORDINAL_ULEB
            ordinal, off = uleb(data, off)
        elif opcode == 0x30:  # SET_DYLIB_SPECIAL_IMM
            ordinal = imm - 16 if imm else 0
        elif opcode == 0x40:  # SET_SYMBOL_TRAILING_FLAGS_IMM
            sym = cstr(data, off)
            off = data.index(b"\0", off) + 1
        elif opcode == 0x50:  # SET_TYPE_IMM
            btype = imm
        elif opcode == 0x60:  # SET_ADDEND_SLEB
            _, off = uleb(data, off)
        elif opcode == 0x70:  # SET_SEGMENT_AND_OFFSET_ULEB
            seg_off, off = uleb(data, off)
        elif opcode in (0x80, 0xA0, 0x90):  # ADD_ADDR_ULEB, DO_BIND_ADD_ADDR_ULEB, DO_BIND
            extra = 0
            if opcode == 0x80:
                extra, off = uleb(data, off)
            elif opcode == 0xA0:
                extra, off = uleb(data, off)
            if opcode in (0x90, 0xA0):
                imports.append((ordinal, sym, btype))
                if slots is not None:
                    slots[seg_off] = sym
                seg_off += 8 + extra
            else:
                seg_off += extra
        elif opcode == 0xB0:  # DO_BIND_ADD_ADDR_IMMSCALED
            imports.append((ordinal, sym, btype))
            if slots is not None:
                slots[seg_off] = sym
            seg_off += 8 + imm * 8
        elif opcode == 0xC0:  # DO_BIND_ULEB_TIMES_SKIPPING_ULEB
            count, off = uleb(data, off)
            skip, off = uleb(data, off)
            for _ in range(count):
                imports.append((ordinal, sym, btype))
                if slots is not None:
                    slots[seg_off] = sym
                seg_off += 8 + skip
        else:
            raise CheckError("unknown bind opcode 0x%02x at offset %d" % (op, off - 1))
    return imports


def walk_export_trie(data, off=0, prefix="", out=None):
    """Return the list of exported symbol names (terminal nodes), depth-first."""
    if out is None:
        out = []
    if off >= len(data):
        raise CheckError("export trie offset past the end")
    term_size, p = uleb(data, off)
    if term_size:
        out.append(prefix)
    p += term_size  # terminal info (flags, address, ...) is skipped
    count = data[p]
    p += 1
    for _ in range(count):
        label = cstr(data, p)
        p = data.index(b"\0", p) + 1
        child, p = uleb(data, p)
        walk_export_trie(data, child, prefix + label, out)
    return out


class Image:
    def __init__(self, path):
        with open(path, "rb") as f:
            self.data = f.read()
        d = self.data
        if len(d) < 32:
            raise CheckError("file shorter than a Mach-O header")
        (self.magic, self.cputype, self.cpusubtype, self.filetype, self.ncmds,
         self.sizeofcmds, self.flags, self.reserved) = struct.unpack_from("<8I", d, 0)
        if self.magic != MH_MAGIC_64:
            raise CheckError("magic 0x%08x, want MH_MAGIC_64 0xfeedfacf" % self.magic)
        self.segments = []   # (segname, vmaddr, vmsize, fileoff, filesize, initprot, sections)
        self.dylibs = []     # (cmd, name)
        self.imports = []    # (dylib_name, symbol)
        self.exports = []
        self.lc_names = []
        self.entryoff = None
        self.codesig = None  # (dataoff, datasize)
        self.slots = {}      # GOT slot offset (in its segment) -> bound symbol
        self.dyld_info = None
        off = 32
        end = 32 + self.sizeofcmds
        if end > len(d):
            raise CheckError("sizeofcmds runs past the end of the file")
        for _ in range(self.ncmds):
            cmd, cmdsize = struct.unpack_from("<2I", d, off)
            if cmdsize < 8 or off + cmdsize > end:
                raise CheckError("load command at %d has bad cmdsize %d" % (off, cmdsize))
            self.lc_names.append(cmd)
            self._load(cmd, off, cmdsize)
            off += cmdsize
        if off != end:
            raise CheckError("load commands end at %d, sizeofcmds says %d" % (off, end))
        self._dyld_info()

    def _load(self, cmd, off, cmdsize):
        d = self.data
        if cmd == LC_SEGMENT_64:
            (segname, vmaddr, vmsize, fileoff, filesize, maxprot, initprot,
             nsects, flags) = struct.unpack_from("<16s4Q4I", d, off + 8)
            sections = []
            so = off + 72
            for _ in range(nsects):
                (sectname, secseg, addr, size, sfoff, align, reloff, nreloc,
                 sflags, r1, r2, r3) = struct.unpack_from("<16s16s2Q8I", d, so)
                sections.append({
                    "segname": secseg.rstrip(b"\0").decode(),
                    "sectname": sectname.rstrip(b"\0").decode(),
                    "addr": addr, "size": size, "offset": sfoff,
                    "align": align, "flags": sflags,
                })
                so += 80
            self.segments.append({
                "segname": segname.rstrip(b"\0").decode(), "vmaddr": vmaddr,
                "vmsize": vmsize, "fileoff": fileoff, "filesize": filesize,
                "maxprot": maxprot, "initprot": initprot, "sections": sections,
            })
        elif cmd in (LC_LOAD_DYLIB, LC_ID_DYLIB, LC_LOAD_DYLINKER, LC_RPATH):
            name_off = struct.unpack_from("<I", d, off + 8)[0]
            self.dylibs.append((cmd, cstr(d, off + name_off)))
        elif cmd == LC_MAIN:
            self.entryoff = struct.unpack_from("<Q", d, off + 8)[0]
        elif cmd == LC_CODE_SIGNATURE:
            self.codesig = struct.unpack_from("<2I", d, off + 8)
        elif cmd in (LC_DYLD_INFO_ONLY, LC_DYLD_INFO):
            self.dyld_info = struct.unpack_from("<10I", d, off + 8)
        elif cmd in (LC_DYLD_CHAINED_FIXUPS, LC_DYLD_EXPORTS_TRIE):
            raise CheckError("unsupported load command 0x%x (chained fixups or exports trie)" % cmd)

    def _dyld_info(self):
        if self.dyld_info is None:
            if self.filetype == MH_EXECUTE and self.imports == []:
                return
            return
        (rebase_off, rebase_size, bind_off, bind_size, weak_off, weak_size,
         lazy_off, lazy_size, export_off, export_size) = self.dyld_info
        if bind_size:
            raw = self.data[bind_off:bind_off + bind_size]
            ords = [n for c, n in self.dylibs if c == LC_LOAD_DYLIB]
            self.slots = {}
            for ordinal, sym, _btype in parse_bind(raw, self.slots):
                dl = ords[ordinal - 1] if 0 < ordinal <= len(ords) else "?"
                self.imports.append((dl, sym))
        if export_size:
            raw = self.data[export_off:export_off + export_size]
            self.exports = walk_export_trie(raw, 0, "")

    def call_sites(self):
        """Decode every `adrp x16, got; ldr x16, [x16, #o]; blr x16` triple in __text and return
        [(pc, symbol)] where symbol is the libSystem symbol bound to that GOT slot."""
        text = [s for g in self.segments for s in g["sections"]
                if s["segname"] == "__TEXT" and s["sectname"] == "__text"]
        data = [s for g in self.segments for s in g["sections"]
                if s["segname"] == "__DATA" and s["sectname"] == "__got"]
        if not text or not data:
            raise CheckError("no __text or no __got section")
        t = text[0]
        got = data[0]
        seg = [g for g in self.segments if g["segname"] == "__DATA"][0]
        out = []
        code = self.data[t["offset"]:t["offset"] + t["size"]]
        for i in range(0, len(code) - 11, 4):
            w0, w1, w2 = struct.unpack_from("<3I", code, i)
            if (w0 & 0x9F00001F) != 0x90000010:
                continue
            if (w1 & 0xFFC003FF) != 0xF9400210 or w2 != 0xD63F0200:
                continue
            immlo = (w0 >> 29) & 3
            immhi = (w0 >> 5) & 0x7FFFF
            imm = (immhi << 2) | immlo
            if imm & (1 << 20):
                imm -= 1 << 21
            pc = t["addr"] + i
            page = (pc & ~0xFFF) + (imm << 12)
            gva = page + (((w1 >> 10) & 0xFFF) << 3)
            slot = gva - seg["vmaddr"]
            if not (got["addr"] <= gva < got["addr"] + got["size"]):
                raise CheckError("call at 0x%x: GOT address 0x%x outside __got" % (pc, gva))
            if slot not in self.slots:
                raise CheckError("call at 0x%x: GOT slot %d is not bound" % (pc, slot))
            out.append((pc, self.slots[slot]))
        return out

    def branch_problem(self):
        """Return None when every B and BL in __text reaches code inside __text and is not a
        branch to itself. An unpatched call keeps its placeholder immediate 0, which is `bl .`
        (a loop that never returns): the process then runs until it is killed."""
        text = [s for g in self.segments for s in g["sections"]
                if s["segname"] == "__TEXT" and s["sectname"] == "__text"]
        if not text:
            return "no __text section"
        t = text[0]
        code = self.data[t["offset"]:t["offset"] + t["size"]]
        for i in range(0, len(code) - 3, 4):
            (w,) = struct.unpack_from("<I", code, i)
            if (w >> 26) not in (0x05, 0x25):  # B, BL
                continue
            imm = w & 0x3FFFFFF
            if imm & 0x2000000:
                imm -= 0x4000000
            pc = t["addr"] + i
            if imm == 0:
                return "branch at 0x%x to itself (unpatched call)" % pc
            target = pc + imm * 4
            if not (t["addr"] <= target < t["addr"] + t["size"]):
                return "branch at 0x%x to 0x%x, outside __text" % (pc, target)
        return None

    def signature_problem(self):
        """Return None when the embedded ad-hoc signature is well-formed and its page hashes match."""
        if self.codesig is None:
            return "no LC_CODE_SIGNATURE"
        dataoff, datasize = self.codesig
        d = self.data
        if dataoff + datasize > len(d):
            return "LC_CODE_SIGNATURE runs past the end of the file"
        blob = d[dataoff:dataoff + datasize]
        if len(blob) < 12:
            return "signature blob too short"
        magic, length, count = struct.unpack_from(">3I", blob, 0)
        if magic != CSMAGIC_EMBEDDED_SIGNATURE:
            return "SuperBlob magic 0x%08x" % magic
        if length != datasize:
            return "SuperBlob length %d, LC_CODE_SIGNATURE says %d" % (length, datasize)
        cd_off = None
        for i in range(count):
            btype, boff = struct.unpack_from(">2I", blob, 12 + 8 * i)
            if btype == CSSLOT_CODEDIRECTORY:
                cd_off = boff
        if cd_off is None:
            return "no CodeDirectory slot"
        cd = blob[cd_off:]
        cdmagic, cdlen, version, cdflags, hashoff, identoff, nspecial, ncode, codelimit = \
            struct.unpack_from(">9I", cd, 0)
        if cdmagic != CSMAGIC_CODEDIRECTORY:
            return "CodeDirectory magic 0x%08x" % cdmagic
        hashsize, hashtype, platform, pagesz = struct.unpack_from(">4B", cd, 36)
        if hashtype != 2 or hashsize != 32:
            return "hash type %d size %d, want SHA-256 (2, 32)" % (hashtype, hashsize)
        pagesize = 1 << pagesz
        if codelimit != dataoff:
            return "codeLimit %d, want the LC_CODE_SIGNATURE offset %d" % (codelimit, dataoff)
        want = (codelimit + pagesize - 1) // pagesize
        if ncode != want:
            return "nCodeSlots %d, want %d" % (ncode, want)
        for i in range(ncode):
            start = i * pagesize
            end = min(start + pagesize, codelimit)
            got = cd[hashoff + 32 * i: hashoff + 32 * i + 32]
            if got != hashlib.sha256(d[start:end]).digest():
                return "page %d hash mismatch" % i
        ident_end = cd.index(b"\0", identoff)
        self.ident = cd[identoff:ident_end].decode()
        return None

    def summary(self):
        lines = []
        lines.append("cputype 0x%08x" % self.cputype)
        lines.append("filetype %d" % self.filetype)
        lines.append("flags 0x%08x" % self.flags)
        for seg in self.segments:
            lines.append("segment %s" % seg["segname"])
            for sec in seg["sections"]:
                lines.append("section %s,%s" % (sec["segname"], sec["sectname"]))
        for cmd, name in self.dylibs:
            if cmd == LC_LOAD_DYLIB:
                lines.append("dylib %s" % name)
            elif cmd == LC_ID_DYLIB:
                lines.append("id %s" % name)
            elif cmd == LC_LOAD_DYLINKER:
                lines.append("dyld %s" % name)
        for dl, sym in self.imports:
            lines.append("import %s %s" % (dl, sym))
        for name in sorted(self.exports):
            lines.append("export %s" % name)
        lines.append("entry %s" % ("yes" if self.entryoff is not None else "no"))
        lines.append("codesig %s" % ("yes" if self.codesig else "no"))
        return lines


def parse(path):
    try:
        img = Image(path)
    except (CheckError, struct.error, ValueError) as e:
        raise CheckError("%s: %s" % (path, e))
    return img


def cmd_compare(oracle_path, out_path):
    o = parse(oracle_path)
    s = parse(out_path)
    problems = []
    if s.cputype != o.cputype:
        problems.append("cputype 0x%08x, oracle 0x%08x" % (s.cputype, o.cputype))
    if s.filetype != o.filetype:
        problems.append("filetype %d, oracle %d" % (s.filetype, o.filetype))
    if s.flags != o.flags:
        problems.append("flags 0x%08x, oracle 0x%08x" % (s.flags, o.flags))
    os_ = [(x["segname"], x["sectname"]) for g in o.segments for x in g["sections"]]
    ss_ = [(x["segname"], x["sectname"]) for g in s.segments for x in g["sections"]]
    if sorted(os_) != sorted(ss_):
        problems.append("sections %s, oracle %s" % (sorted(ss_), sorted(os_)))
    if sorted(o.segments and [g["segname"] for g in o.segments]) != \
            sorted([g["segname"] for g in s.segments]):
        problems.append("segments differ from oracle")
    if sorted(n for c, n in o.dylibs if c == LC_LOAD_DYLIB) != \
            sorted(n for c, n in s.dylibs if c == LC_LOAD_DYLIB):
        problems.append("dylibs differ from oracle")
    if sorted(o.imports) != sorted(s.imports):
        problems.append("imports %s, oracle %s" % (sorted(s.imports), sorted(o.imports)))
    if sorted(o.exports) != sorted(s.exports):
        problems.append("exports %s, oracle %s" % (sorted(s.exports), sorted(o.exports)))
    if (o.entryoff is None) != (s.entryoff is None):
        problems.append("LC_MAIN presence differs from oracle")
    sp = s.signature_problem()
    if sp is not None:
        problems.append("code signature: %s" % sp)
    if problems:
        for p in problems:
            print("DIFF %s" % p)
        return 1
    print("SAME %s (%d sections, %d imports, %d exports, signature valid)" %
          (out_path, len(ss_), len(s.imports), len(s.exports)))
    return 0


def main(argv):
    if len(argv) == 3 and argv[1] == "summary":
        for line in parse(argv[2]).summary():
            print(line)
        return 0
    if len(argv) == 3 and argv[1] == "verify":
        img = parse(argv[2])
        sp = img.signature_problem()
        if sp is not None:
            print("FAIL %s: %s" % (argv[2], sp))
            return 1
        bp = img.branch_problem()
        if bp is not None:
            print("FAIL %s: %s" % (argv[2], bp))
            return 1
        try:
            calls = img.call_sites()
        except CheckError as e:
            print("FAIL %s: %s" % (argv[2], e))
            return 1
        counts = {}
        for _pc, sym in calls:
            counts[sym] = counts.get(sym, 0) + 1
        print("OK %s: signature %s valid; libSystem calls %s" %
              (argv[2], img.ident, ", ".join("%s x%d" % (k, counts[k]) for k in sorted(counts))))
        return 0
    if len(argv) == 4 and argv[1] == "compare":
        return cmd_compare(argv[2], argv[3])
    print(__doc__)
    return 2


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv))
    except CheckError as e:
        print("FAIL %s" % e)
        sys.exit(1)
