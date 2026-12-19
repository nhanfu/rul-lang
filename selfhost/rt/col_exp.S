# selfhost/rt/col_exp.S: the column Exp of selfhost/x64.rul (cf_lnexp), one f64 lane: a copy of
# emit_avx2_exp_ymm (src/aot.rs); assembled like col_ln.S.
        .intel_syntax noprefix
        .text
        # x in xmm0 -> exp(x) in xmm0 (lane-wise copy of emit_avx2_exp_ymm); scratch xmm1..6, rax
        movapd xmm6, xmm0
        mov rax, 0xC0874910D52D3052
        movq xmm4, rax
        maxsd xmm0, xmm4
        mov rax, 0x40862E42FEFA39EF
        movq xmm4, rax
        minsd xmm0, xmm4
        mov rax, 0x3FF71547652B82FE
        movq xmm4, rax
        movapd xmm1, xmm0
        mulsd xmm1, xmm4
        roundsd xmm1, xmm1, 8
        mov rax, 0x3FE62E42FEE00000
        movq xmm4, rax
        movapd xmm2, xmm1
        mulsd xmm2, xmm4
        subsd xmm0, xmm2
        mov rax, 0x3DEA39EF35793C76
        movq xmm4, rax
        movapd xmm2, xmm1
        mulsd xmm2, xmm4
        subsd xmm0, xmm2
        mov rax, 0x3FE0000000000000
        movq xmm4, rax
        movapd xmm3, xmm1
        mulsd xmm3, xmm4
        roundsd xmm3, xmm3, 9
        subsd xmm1, xmm3
        mov rax, 0x43300000000003FF
        movq xmm4, rax
        addsd xmm3, xmm4
        psllq xmm3, 52
        addsd xmm1, xmm4
        psllq xmm1, 52
        mov rax, 0x3e21eed8eff8d898
        movq xmm2, rax
        .irp c, 0x3e5ae64567f544e4, 0x3e927e4fb7789f5c, 0x3ec71de3a556c734, 0x3efa01a01a01a01a, 0x3f2a01a01a01a01a, 0x3f56c16c16c16c17, 0x3f81111111111111, 0x3fa5555555555555, 0x3fc5555555555555, 0x3FE0000000000000, 0x3FF0000000000000, 0x3FF0000000000000
        mov rax, \c
        movq xmm4, rax
        vfmadd213sd xmm2, xmm0, xmm4
        .endr
        movapd xmm0, xmm2
        mulsd xmm0, xmm3
        mulsd xmm0, xmm1
        movapd xmm1, xmm6
        # x < CLAMP_LO -> +0
        mov rax, 0xC0874910D52D3052
        movq xmm4, rax
        movapd xmm2, xmm1
        cmpsd xmm2, xmm4, 1
        andnpd xmm2, xmm0
        movapd xmm0, xmm2
        # CLAMP_HI < x -> +inf
        mov rax, 0x40862E42FEFA39EF
        movq xmm2, rax
        cmpsd xmm2, xmm1, 1
        movapd xmm5, xmm2
        andnpd xmm5, xmm0
        movapd xmm0, xmm5
        mov rax, 0x7FF0000000000000
        movq xmm4, rax
        andpd xmm2, xmm4
        orpd xmm0, xmm2
        # nan -> qnan
        movapd xmm2, xmm1
        cmpsd xmm2, xmm1, 3
        movapd xmm5, xmm2
        andnpd xmm5, xmm0
        movapd xmm0, xmm5
        mov rax, 0x7FF8000000000000
        movq xmm4, rax
        andpd xmm2, xmm4
        orpd xmm0, xmm2
