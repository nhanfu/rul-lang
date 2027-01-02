/* sha256 of examples/ftlc by hand, x86-64 Linux, no libc.
 *
 * Same input, same work and same output as ../sha256.rux and ../cpp/main.cpp: 16 MiB of xorshift64 bytes,
 * hashed 4 times with one byte less each time.
 *
 *   gcc -nostdlib -static -no-pie sha256.S            SHA extensions if the CPU has them, else the AVX2 code
 *   gcc -nostdlib -static -no-pie -DPLAIN sha256.S    AVX2 + BMI2 only: what ftlc and -march=haswell may use
 *
 * Both need AVX2 and BMI2.
 */
        .intel_syntax noprefix

#define N 16777216
#define ROUNDS 4

        .section .rodata
        .align 64
K256:
        .long 0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5
        .long 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174
        .long 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da
        .long 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967
        .long 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85
        .long 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070
        .long 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3
        .long 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
BSWAP:                                  /* big-endian dwords */
        .byte 3,2,1,0, 7,6,5,4, 11,10,9,8, 15,14,13,12
        .byte 3,2,1,0, 7,6,5,4, 11,10,9,8, 15,14,13,12
LO_PAIR:                                /* dwords 0 and 2 to places 0 and 1, the rest zero */
        .byte 0,1,2,3, 8,9,10,11, -1,-1,-1,-1, -1,-1,-1,-1
        .byte 0,1,2,3, 8,9,10,11, -1,-1,-1,-1, -1,-1,-1,-1
HI_PAIR:                                /* dwords 0 and 2 to places 2 and 3 */
        .byte -1,-1,-1,-1, -1,-1,-1,-1, 0,1,2,3, 8,9,10,11
        .byte -1,-1,-1,-1, -1,-1,-1,-1, 0,1,2,3, 8,9,10,11
H0:     .long 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19

        .bss
        .align 64
msg:    .skip N
tail:   .skip 128
state:  .skip 32
outb:   .skip 32
use_ni: .skip 4
        .align 32
wk:     .skip 16 * 32                   /* W[t] + K[t] of two blocks, 4 words of each per row */

        .text

/* ---------------------------------------------------------------- SHA extensions */
#ifndef PLAIN
/* four rounds; xmm0 holds W+K on entry, xmm1 = ABEF, xmm2 = CDGH */
.macro QUAD_LOAD m, off
        movdqu  xmm0, [rsi + \off]
        pshufb  xmm0, xmm8
        movdqa  \m, xmm0
        paddd   xmm0, [rip + K256 + \off]
.endm
.macro QUAD i, cur, prev, next, msg2, msg1
        .ifge \i - 4
        movdqa  xmm0, \cur
        paddd   xmm0, [rip + K256 + 16 * \i]
        .endif
        sha256rnds2 xmm2, xmm1
        .if \msg2
        movdqa  xmm7, \cur
        palignr xmm7, \prev, 4
        paddd   \next, xmm7
        sha256msg2 \next, \cur
        .endif
        pshufd  xmm0, xmm0, 0x0E
        sha256rnds2 xmm1, xmm2
        .if \msg1
        sha256msg1 \prev, \cur
        .endif
.endm

/* compress_ni(rsi = blocks, rcx = count > 0), state in place */
compress_ni:
        movdqu  xmm1, [rip + state]             /* DCBA */
        movdqu  xmm2, [rip + state + 16]        /* HGFE */
        movdqu  xmm8, [rip + BSWAP]
        pshufd  xmm1, xmm1, 0xB1
        pshufd  xmm2, xmm2, 0x1B
        movdqa  xmm7, xmm1
        palignr xmm1, xmm2, 8                   /* ABEF */
        pblendw xmm2, xmm7, 0xF0                /* CDGH */
1:      movdqa  xmm9, xmm1
        movdqa  xmm10, xmm2
        QUAD_LOAD xmm3, 0
        QUAD 0, xmm3, xmm6, xmm4, 0, 0
        QUAD_LOAD xmm4, 16
        QUAD 1, xmm4, xmm3, xmm5, 0, 1
        QUAD_LOAD xmm5, 32
        QUAD 2, xmm5, xmm4, xmm6, 0, 1
        QUAD_LOAD xmm6, 48
        QUAD 3, xmm6, xmm5, xmm3, 1, 1
        QUAD 4, xmm3, xmm6, xmm4, 1, 1
        QUAD 5, xmm4, xmm3, xmm5, 1, 1
        QUAD 6, xmm5, xmm4, xmm6, 1, 1
        QUAD 7, xmm6, xmm5, xmm3, 1, 1
        QUAD 8, xmm3, xmm6, xmm4, 1, 1
        QUAD 9, xmm4, xmm3, xmm5, 1, 1
        QUAD 10, xmm5, xmm4, xmm6, 1, 1
        QUAD 11, xmm6, xmm5, xmm3, 1, 1
        QUAD 12, xmm3, xmm6, xmm4, 1, 1
        QUAD 13, xmm4, xmm3, xmm5, 1, 0
        QUAD 14, xmm5, xmm4, xmm6, 1, 0
        QUAD 15, xmm6, xmm5, xmm3, 0, 0
        paddd   xmm1, xmm9
        paddd   xmm2, xmm10
        add     rsi, 64
        dec     rcx
        jnz     1b
        pshufd  xmm1, xmm1, 0x1B                /* FEBA */
        pshufd  xmm2, xmm2, 0xB1                /* DCHG */
        movdqa  xmm7, xmm1
        pblendw xmm1, xmm2, 0xF0                /* DCBA */
        palignr xmm2, xmm7, 8                   /* HGFE */
        movdqu  [rip + state], xmm1
        movdqu  [rip + state + 16], xmm2
        ret
#endif

/* ---------------------------------------------------------------- AVX2 + BMI2 */
/* The schedule of two blocks at once, one in each 128 bit half: x0..x3 hold the last 16 words, x0 gets the
   next 4. ymm4..ymm7 are scratch, ymm8 = LO_PAIR, ymm9 = HI_PAIR. */
.macro SIGMA1_DUP src                   /* ymm6 = sigma1 of the dwords duplicated into each qword of src */
        vpsrlq  ymm6, \src, 17
        vpsrlq  ymm7, \src, 19
        vpsrld  \src, \src, 10
        vpxor   ymm6, ymm6, ymm7
        vpxor   ymm6, ymm6, \src
.endm
.macro SCHEDULE x0, x1, x2, x3, row
        vpalignr ymm4, \x1, \x0, 4              /* W[t-15] */
        vpalignr ymm5, \x3, \x2, 4              /* W[t-7] */
        vpaddd  \x0, \x0, ymm5
        vpsrld  ymm6, ymm4, 7                   /* sigma0 */
        vpslld  ymm7, ymm4, 25
        vpsrld  ymm5, ymm4, 18
        vpor    ymm6, ymm6, ymm7
        vpslld  ymm7, ymm4, 14
        vpor    ymm5, ymm5, ymm7
        vpsrld  ymm4, ymm4, 3
        vpxor   ymm6, ymm6, ymm5
        vpxor   ymm6, ymm6, ymm4
        vpaddd  \x0, \x0, ymm6
        vpshufd ymm4, \x3, 0xFA                 /* W[t-2], W[t-1] */
        SIGMA1_DUP ymm4
        vpshufb ymm6, ymm6, ymm8
        vpaddd  \x0, \x0, ymm6                  /* words t, t+1 */
        vpshufd ymm4, \x0, 0x50
        SIGMA1_DUP ymm4
        vpshufb ymm6, ymm6, ymm9
        vpaddd  \x0, \x0, ymm6                  /* words t+2, t+3 */
        vpaddd  ymm4, \x0, [r15 + 32 * \row]    /* + K */
        vmovdqa [rbp + 32 * \row], ymm4
.endm

/* one round; the names of the eight state registers rotate, no value is moved */
.macro ROUND a, b, c, d, e, f, g, h, off
        rorx    r12d, \e, 6
        rorx    r13d, \e, 11
        add     \h, [rbp + \off]
        andn    r14d, \e, \g
        xor     r12d, r13d
        rorx    r13d, \e, 25
        xor     r12d, r13d                      /* Sigma1 */
        mov     r13d, \f
        and     r13d, \e
        xor     r14d, r13d                      /* Ch */
        add     \h, r12d
        rorx    r12d, \a, 2
        add     \h, r14d
        rorx    r13d, \a, 13
        mov     r14d, \a
        add     \d, \h
        xor     r12d, r13d
        rorx    r13d, \a, 22
        xor     r12d, r13d                      /* Sigma0 */
        mov     r13d, \a
        or      r13d, \c
        and     r14d, \c
        and     r13d, \b
        add     \h, r12d
        or      r13d, r14d                      /* Maj */
        add     \h, r13d
.endm
.macro EIGHT row
        ROUND eax, ebx, ecx, edx, r8d, r9d, r10d, r11d, (32 * \row + 0)
        ROUND r11d, eax, ebx, ecx, edx, r8d, r9d, r10d, (32 * \row + 4)
        ROUND r10d, r11d, eax, ebx, ecx, edx, r8d, r9d, (32 * \row + 8)
        ROUND r9d, r10d, r11d, eax, ebx, ecx, edx, r8d, (32 * \row + 12)
        ROUND r8d, r9d, r10d, r11d, eax, ebx, ecx, edx, (32 * \row + 32)
        ROUND edx, r8d, r9d, r10d, r11d, eax, ebx, ecx, (32 * \row + 36)
        ROUND ecx, edx, r8d, r9d, r10d, r11d, eax, ebx, (32 * \row + 40)
        ROUND ebx, ecx, edx, r8d, r9d, r10d, r11d, eax, (32 * \row + 44)
.endm

/* the 64 rounds on the W+K rows at rbp (rbp moved by 16 takes the second block), added to state */
rounds:
        mov     eax, [rip + state + 0]
        mov     ebx, [rip + state + 4]
        mov     ecx, [rip + state + 8]
        mov     edx, [rip + state + 12]
        mov     r8d, [rip + state + 16]
        mov     r9d, [rip + state + 20]
        mov     r10d, [rip + state + 24]
        mov     r11d, [rip + state + 28]
        EIGHT 0
        EIGHT 2
        EIGHT 4
        EIGHT 6
        EIGHT 8
        EIGHT 10
        EIGHT 12
        EIGHT 14
        add     [rip + state + 0], eax
        add     [rip + state + 4], ebx
        add     [rip + state + 8], ecx
        add     [rip + state + 12], edx
        add     [rip + state + 16], r8d
        add     [rip + state + 20], r9d
        add     [rip + state + 24], r10d
        add     [rip + state + 28], r11d
        ret

/* the schedule of the two blocks in ymm0..ymm3 (already big-endian words) into wk */
schedule:
        lea     r15, [rip + K256]
        lea     rbp, [rip + wk]
        vmovdqu ymm8, [rip + LO_PAIR]
        vmovdqu ymm9, [rip + HI_PAIR]
        .irp row, 0, 1, 2, 3
        vbroadcasti128 ymm5, [r15 + 16 * \row]
        vpaddd  ymm4, ymm\row, ymm5
        vmovdqa [rbp + 32 * \row], ymm4
        .endr
        /* from row 4 on each row of K is broadcast: r15 points at a table of doubled rows */
        lea     r15, [rip + K2X]
        SCHEDULE ymm0, ymm1, ymm2, ymm3, 4
        SCHEDULE ymm1, ymm2, ymm3, ymm0, 5
        SCHEDULE ymm2, ymm3, ymm0, ymm1, 6
        SCHEDULE ymm3, ymm0, ymm1, ymm2, 7
        SCHEDULE ymm0, ymm1, ymm2, ymm3, 8
        SCHEDULE ymm1, ymm2, ymm3, ymm0, 9
        SCHEDULE ymm2, ymm3, ymm0, ymm1, 10
        SCHEDULE ymm3, ymm0, ymm1, ymm2, 11
        SCHEDULE ymm0, ymm1, ymm2, ymm3, 12
        SCHEDULE ymm1, ymm2, ymm3, ymm0, 13
        SCHEDULE ymm2, ymm3, ymm0, ymm1, 14
        SCHEDULE ymm3, ymm0, ymm1, ymm2, 15
        ret

/* compress_avx2(rsi = blocks, rcx = count > 0) */
compress_avx2:
        push    rcx
        push    rsi
        cmp     rcx, 1
        je      2f
        vmovdqu xmm0, [rsi + 0]
        vmovdqu xmm1, [rsi + 16]
        vmovdqu xmm2, [rsi + 32]
        vmovdqu xmm3, [rsi + 48]
        vinserti128 ymm0, ymm0, [rsi + 64], 1
        vinserti128 ymm1, ymm1, [rsi + 80], 1
        vinserti128 ymm2, ymm2, [rsi + 96], 1
        vinserti128 ymm3, ymm3, [rsi + 112], 1
        jmp     3f
2:      vbroadcasti128 ymm0, [rsi + 0]
        vbroadcasti128 ymm1, [rsi + 16]
        vbroadcasti128 ymm2, [rsi + 32]
        vbroadcasti128 ymm3, [rsi + 48]
3:      .irp r, 0, 1, 2, 3
        vpshufb ymm\r, ymm\r, [rip + BSWAP]
        .endr
        call    schedule
        lea     rbp, [rip + wk]
        call    rounds
        pop     rsi
        pop     rcx
        cmp     rcx, 1
        je      4f
        push    rcx
        push    rsi
        lea     rbp, [rip + wk + 16]
        call    rounds
        pop     rsi
        pop     rcx
        add     rsi, 128
        sub     rcx, 2
        jnz     compress_avx2
4:      ret

/* compress(rsi = blocks, rcx = count > 0) */
compress:
#ifndef PLAIN
        cmp     dword ptr [rip + use_ni], 0
        jne     compress_ni
#endif
        jmp     compress_avx2

/* sha256(rdx = length of msg), digest words in state */
sha256:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        push    rdx
        vmovdqu ymm0, [rip + H0]
        vmovdqu [rip + state], ymm0
        mov     rcx, rdx
        shr     rcx, 6
        jz      1f
        lea     rsi, [rip + msg]
        call    compress
1:      mov     rdx, [rsp]
        /* the padded tail: one block or two */
        vpxor   xmm0, xmm0, xmm0
        .irp off, 0, 32, 64, 96
        vmovdqu [rip + tail + \off], ymm0
        .endr
        mov     rcx, rdx
        and     rcx, 63
        mov     rsi, rdx
        and     rsi, -64
        lea     rax, [rip + msg]
        add     rsi, rax
        lea     rdi, [rip + tail]
        mov     rbx, rcx                        /* rest */
        rep     movsb
        mov     byte ptr [rdi], 0x80
        mov     eax, 64
        mov     ecx, 128
        cmp     rbx, 56
        cmovae  eax, ecx                        /* end */
        shl     rdx, 3
        bswap   rdx
        lea     rsi, [rip + tail]
        mov     [rsi + rax - 8], rdx
        mov     ecx, eax
        shr     ecx, 6
        call    compress
        pop     rdx
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        vzeroupper
        ret

        .globl _start
_start:
#ifndef PLAIN
        mov     eax, 7
        xor     ecx, ecx
        cpuid
        bt      ebx, 29                         /* SHA */
        setc    byte ptr [rip + use_ni]
#endif
        /* K rows doubled, for both halves of a ymm */
        lea     rsi, [rip + K256]
        lea     rdi, [rip + K2X]
        xor     ecx, ecx
1:      vbroadcasti128 ymm0, [rsi + rcx]
        vmovdqa [rdi + 2 * rcx], ymm0
        add     ecx, 16
        cmp     ecx, 256
        jb      1b

        lea     rdi, [rip + msg]
        mov     rax, 88172645463325252
        xor     ecx, ecx
2:      mov     rdx, rax
        shl     rdx, 13
        xor     rax, rdx
        mov     rdx, rax
        shr     rdx, 7
        xor     rax, rdx
        mov     rdx, rax
        shl     rdx, 17
        xor     rax, rdx
        mov     [rdi + rcx], al
        inc     rcx
        cmp     rcx, N
        jb      2b

        xor     r14d, r14d                      /* r */
        xor     r15d, r15d                      /* acc */
3:      mov     rdx, N
        sub     rdx, r14
        call    sha256
        mov     eax, [rip + state]
        shl     rax, 32
        mov     ecx, [rip + state + 4]
        or      rax, rcx
        xor     r15, rax
        mov     al, [rip + state + 28]          /* last byte of the digest */
        lea     rdi, [rip + msg]
        mov     [rdi + r14], al
        inc     r14
        cmp     r14, ROUNDS
        jb      3b

        /* 20 decimal digits of acc & INT64_MAX and a newline */
        mov     rax, r15
        btr     rax, 63
        lea     rdi, [rip + outb]
        mov     byte ptr [rdi + 20], 10
        mov     ecx, 19
        mov     rbx, 10
4:      xor     edx, edx
        div     rbx
        add     dl, 48
        mov     [rdi + rcx], dl
        dec     ecx
        jns     4b
        mov     eax, 1
        mov     rsi, rdi
        mov     edi, 1
        mov     edx, 21
        syscall
        mov     eax, 60
        xor     edi, edi
        syscall

        .bss
        .align 32
K2X:    .skip 512

        .section .note.GNU-stack, "", @progbits
