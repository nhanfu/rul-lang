# selfhost/rt/col_ln.S: the column Ln of selfhost/x64.rul (cf_lnexp), one f64 lane: a copy of
# emit_avx2_ln_ymm (src/aot.rs) operation by operation, so a lane gets the bits of the AVX2 kernel.
# Assemble with: as --64 col_ln.S -o t.o && objcopy -O binary -j .text t.o t.bin; the bytes are the
# cf_lnexp chunks of x64.rul.
        .intel_syntax noprefix
        .text
        # x in xmm0 -> ln(x) in xmm0 (lane-wise copy of emit_avx2_ln_ymm); scratch xmm1..6, rax
        movapd xmm6, xmm0
        mov rax, 0x0010000000000000
        movq xmm4, rax
        movapd xmm3, xmm0
        cmpsd xmm3, xmm4, 1
        mov rax, 0x4350000000000000
        movq xmm4, rax
        movapd xmm2, xmm0
        mulsd xmm2, xmm4
        andpd xmm2, xmm3
        movapd xmm5, xmm3
        andnpd xmm5, xmm0
        movapd xmm0, xmm5
        orpd xmm0, xmm2
        mov rax, 0x7FF0000000000000
        movq xmm4, rax
        movapd xmm1, xmm0
        andpd xmm1, xmm4
        psrlq xmm1, 52
        mov rax, 0x4330000000000000
        movq xmm4, rax
        orpd xmm1, xmm4
        mov rax, 0x43300000000003FE
        movq xmm4, rax
        subsd xmm1, xmm4
        mov rax, 0x404B000000000000
        movq xmm4, rax
        andpd xmm3, xmm4
        subsd xmm1, xmm3
        mov rax, 0x000FFFFFFFFFFFFF
        movq xmm4, rax
        movapd xmm2, xmm0
        andpd xmm2, xmm4
        mov rax, 0x3FE0000000000000
        movq xmm4, rax
        orpd xmm2, xmm4
        mov rax, 0x3FE6A09E667F3BCD
        movq xmm4, rax
        movapd xmm3, xmm2
        cmpsd xmm3, xmm4, 1
        movapd xmm0, xmm2
        andpd xmm0, xmm3
        addsd xmm2, xmm0
        mov rax, 0x3FF0000000000000
        movq xmm4, rax
        andpd xmm3, xmm4
        subsd xmm1, xmm3
        movapd xmm0, xmm2
        subsd xmm0, xmm4
        addsd xmm2, xmm4
        divsd xmm0, xmm2
        movapd xmm2, xmm0
        movapd xmm3, xmm2
        mulsd xmm3, xmm2
        mov rax, 0x3FC2F112DF3E5244
        movq xmm0, rax
        mov rax, 0x3FC39A09D078C69F
        movq xmm4, rax
        vfmadd213sd xmm0, xmm3, xmm4
        mov rax, 0x3FC7466496CB03DE
        movq xmm4, rax
        vfmadd213sd xmm0, xmm3, xmm4
        mov rax, 0x3FCC71C51D8E78AF
        movq xmm4, rax
        vfmadd213sd xmm0, xmm3, xmm4
        mov rax, 0x3FD2492494229359
        movq xmm4, rax
        vfmadd213sd xmm0, xmm3, xmm4
        mov rax, 0x3FD999999997FA04
        movq xmm4, rax
        vfmadd213sd xmm0, xmm3, xmm4
        mov rax, 0x3FE5555555555593
        movq xmm4, rax
        vfmadd213sd xmm0, xmm3, xmm4
        mulsd xmm0, xmm3
        movapd xmm3, xmm2
        addsd xmm3, xmm2
        vfmadd213sd xmm0, xmm2, xmm3
        mov rax, 0x3DEA39EF35793C76
        movq xmm2, rax
        vfmadd213sd xmm2, xmm1, xmm0
        mov rax, 0x3FE62E42FEE00000
        movq xmm0, rax
        vfmadd213sd xmm0, xmm1, xmm2
        movapd xmm1, xmm6
        # x == 0 -> -inf
        xorpd xmm4, xmm4
        movapd xmm2, xmm1
        cmpsd xmm2, xmm4, 0
        movapd xmm5, xmm2
        andnpd xmm5, xmm0
        movapd xmm0, xmm5
        mov rax, 0xFFF0000000000000
        movq xmm4, rax
        andpd xmm2, xmm4
        orpd xmm0, xmm2
        # x == +inf -> +inf
        mov rax, 0x7FF0000000000000
        movq xmm4, rax
        movapd xmm2, xmm1
        cmpsd xmm2, xmm4, 0
        movapd xmm5, xmm2
        andnpd xmm5, xmm0
        movapd xmm0, xmm5
        andpd xmm2, xmm4
        orpd xmm0, xmm2
        # !(x >= 0) -> qnan: NLE(0, x)
        xorpd xmm2, xmm2
        cmpsd xmm2, xmm1, 6
        movapd xmm5, xmm2
        andnpd xmm5, xmm0
        movapd xmm0, xmm5
        mov rax, 0x7FF8000000000000
        movq xmm4, rax
        andpd xmm2, xmm4
        orpd xmm0, xmm2
