# selfhost/vfy/gen_dispatch.py: the opcode dispatch of the verifier (vf::dispatch), one row per
# opcode or opcode range. gen.py puts it where 8_main.rul has the line `@dispatch`.
rows = [
 ("CmpEq $op OP_CONSTF64", "%e = Add E_F64 0"),
 ("CmpEq $op OP_CONSTI64", "%e = Call vf::s_consti64()"),
 ("CmpEq $op OP_LOCALGET", "%e = Call vf::s_localget()"),
 ("CmpEq $op OP_LOCALSET", "%e = Call vf::s_localset()"),
 ("CmpEq $op OP_CDLEN", "%e = Call vf::s_cdlen()"),
 ("CmpEq $op OP_CDLOAD", "%e = Call vf::s_cdload()"),
 ("RANGE 0x10 0x13", "%e = Call vf::s_arith()"),
 ("CmpEq $op OP_CMPGT", "%e = Call vf::s_cmp()"),
 ("CmpEq $op OP_CMPLT", "%e = Call vf::s_cmp()"),
 ("CmpEq $op OP_CMPEQ", "%e = Call vf::s_cmp()"),
 ("CmpEq $op OP_SELZERO", "%e = Call vf::s_selzero()"),
 ("RANGE 0x16 0x17", "%e = Call vf::s_minmax()"),
 ("RANGE 0x1A 0x1F", "%e = Call vf::s_unary()"),
 ("RANGE 0x25 0x26", "%e = Call vf::s_maskbin()"),
 ("CmpEq $op OP_FMA", "%e = Call vf::s_fma()"),
 ("CmpEq $op OP_MASKNOT", "%e = Call vf::s_masknot()"),
 ("CmpEq $op OP_CAST", "%e = Call vf::s_cast()"),
 ("RANGE 0x2A 0x2F", "%e = Call vf::s_bits()"),
 ("CmpEq $op OP_SHRS", "%e = Call vf::s_shrs()"),
 ("CmpEq $op OP_CMPLTU", "%e = Call vf::s_cmpltu()"),
 ("CmpEq $op OP_ASSERT", "%e = Call vf::s_assert()"),
 ("CmpEq $op OP_ARENAIN", "%e = Call vf::s_arin()"),
 ("CmpEq $op OP_ARENASL", "%e = Call vf::s_arsl()"),
 ("RANGE 0x21 0x22", "%e = Call vf::s_reduce()"),
 ("CmpEq $op OP_REDMIN", "%e = Call vf::s_reduce()"),
 ("CmpEq $op OP_BLOCK", "%e = Call vf::s_block()"),
 ("CmpEq $op OP_LOOP", "%e = Call vf::s_loop()"),
 ("CmpEq $op OP_IF", "%e = Call vf::s_if()"),
 ("CmpEq $op OP_ELSE", "%e = Call vf::s_else()"),
 ("CmpEq $op OP_END", "%e = Call vf::s_end()"),
 ("CmpEq $op OP_BR", "%e = Call vf::s_br()"),
 ("CmpEq $op OP_BRIF", "%e = Call vf::s_brif()"),
 ("CmpEq $op OP_FUNC", "%e = Call vf::s_func()"),
 ("CmpEq $op OP_RETURN", "%e = Call vf::s_return()"),
 ("CmpEq $op OP_CALL", "%e = Call vf::s_call()"),
 ("CmpEq $op OP_CALLARG", "%e = Call vf::s_callarg()"),
 ("CmpEq $op OP_BRTABLE", "%e = Call vf::s_brtable()"),
 ("CmpEq $op OP_CALLINDIRECT", "%e = Call vf::s_calli()"),
 ("CmpEq $op 0x60", "%e = Call vf::s_rnew()"),
 ("CmpEq $op 0x61", "%e = Call vf::s_rgrow()"),
 ("CmpEq $op 0x62", "%e = Call vf::s_rlen()"),
 ("CmpEq $op 0x63", "%e = Call vf::s_rload()"),
 ("CmpEq $op 0x64", "%e = Call vf::s_rstore()"),
 ("CmpEq $op 0x65", "%e = Call vf::s_rfree()"),
 ("CmpEq $op 0x66", "%e = Call vf::s_rlease()"),
 ("CmpEq $op 0x67", "%e = Call vf::s_rendlease()"),
 ("CmpEq $op 0x68", "%e = Call vf::s_rmove()"),
 ("CmpEq $op 0x69", "%e = Call vf::s_rdrop()"),
 ("CmpEq $op OP_ARGC", "%e = Call vf::s_argc()"),
 ("CmpEq $op OP_ARGV", "%e = Call vf::s_io(0)"),
 ("CmpEq $op OP_READ", "%e = Call vf::s_io(1)"),
 ("CmpEq $op OP_WRITE", "%e = Call vf::s_io(2)"),
 ("CmpEq $op OP_EXIT", "%e = Call vf::s_exit()"),
 ("CmpEq $op 0x72", "%e = Call vf::s_openat()"),
 ("CmpEq $op 0x75", "%e = Call vf::s_fd1(0)"),
 ("CmpEq $op 0x76", "%e = Call vf::s_stat()"),
 ("CmpEq $op 0x77", "%e = Call vf::s_fd1(1)"),
]
out = ["# dispatch(): run the semantics of the current node; returns its element type (0: void)",
       "Func vf::dispatch  # (0)", "local %e = 0", "$op = RegionLoad i64x1 2 G_OP"]
for i,(c,a) in enumerate(rows):
    if c.startswith("RANGE"):
        _,lo,hi = c.split()
        out += [f"$l{i} = CmpLt $op {lo}", f"$h{i} = CmpLt {hi} $op", f"$o{i} = MaskOr $l{i} $h{i}", f"$c{i} = MaskNot $o{i}"]
    else:
        out.append(f"$c{i} = {c}")
    out += [f"If $c{i}", f"  {a}", "  Return %e", "End"]
out += ['_ = Call vf::unsup(@"opcode ", $op)', "End 0", ""]

def dispatch():
    return "\n".join(out)
