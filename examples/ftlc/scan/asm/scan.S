/* scan of examples/ftlc by hand, x86-64 Linux, no libc.
 *
 * Same text, same work and same output as ../scan.rux and ../cpp/main.cpp: 40 passes over 4 MiB that look
 * for the next of three bytes and count the spaces.
 *
 *   gcc -nostdlib -static -no-pie scan.S            AVX2, and one pass of 64 bytes gives every match in them
 *   gcc -nostdlib -static -no-pie -DPLAIN scan.S    the algorithm of FTLC's scan.h: SSE2, one search per match
 */
        .intel_syntax noprefix

#define N 4194304
#define ROUNDS 40

        .bss
        .align 64
txt:    .skip N + 64                    /* the zeros past the end are none of the bytes looked for */
outb:   .skip 32

        .text

#ifdef PLAIN
/* find_byte(rsi = p, rdi = e) -> rax: the first '\n', '"' or '\\', else e. xmm1..xmm3 hold the three. */
find_byte:
        mov     rax, rdi
        sub     rax, rsi
        cmp     rax, 16
        jl      3f
1:      movdqu  xmm0, [rsi]
        movdqa  xmm4, xmm0
        movdqa  xmm5, xmm0
        pcmpeqb xmm0, xmm1
        pcmpeqb xmm4, xmm2
        pcmpeqb xmm5, xmm3
        por     xmm0, xmm4
        por     xmm0, xmm5
        pmovmskb eax, xmm0
        test    eax, eax
        jnz     2f
        add     rsi, 16
        mov     rax, rdi
        sub     rax, rsi
        cmp     rax, 16
        jge     1b
        jmp     3f
2:      bsf     eax, eax
        add     rax, rsi
        ret
3:      cmp     rsi, rdi
        jae     5f
        mov     al, [rsi]
        cmp     al, 10
        je      4f
        cmp     al, 34
        je      4f
        cmp     al, 92
        je      4f
        inc     rsi
        jmp     3b
4:      mov     rax, rsi
        ret
5:      mov     rax, rdi
        ret

/* count_byte(rsi = p, rdi = e) -> rax: the spaces in [p, e) */
count_byte:
        xor     r8d, r8d                        /* n */
        movdqa  xmm6, xmm7                      /* the spaces */
        pxor    xmm8, xmm8
1:      mov     rax, rdi
        sub     rax, rsi
        cmp     rax, 32
        jl      4f
        shr     rax, 5
        mov     ecx, 255
        cmp     rax, rcx
        cmova   rax, rcx
        pxor    xmm4, xmm4
        pxor    xmm5, xmm5
2:      movdqu  xmm0, [rsi]
        movdqu  xmm1, [rsi + 16]
        pcmpeqb xmm0, xmm6
        pcmpeqb xmm1, xmm6
        psubb   xmm4, xmm0
        psubb   xmm5, xmm1
        add     rsi, 32
        dec     rax
        jnz     2b
        psadbw  xmm4, xmm8
        psadbw  xmm5, xmm8
        paddq   xmm4, xmm5
        movd    eax, xmm4
        add     r8, rax
        pextrw  eax, xmm4, 4
        add     r8, rax
        jmp     1b
4:      cmp     rsi, rdi
        jae     5f
        xor     eax, eax
        cmp     byte ptr [rsi], 32
        sete    al
        add     r8, rax
        inc     rsi
        jmp     4b
5:      mov     rax, r8
        ret
#endif

        .globl _start
_start:
        /* the text */
        lea     rdi, [rip + txt]
        mov     rax, 88172645463325252
        xor     ecx, ecx
1:      mov     rdx, rax
        shl     rdx, 13
        xor     rax, rdx
        mov     rdx, rax
        shr     rdx, 7
        xor     rax, rdx
        mov     rdx, rax
        shl     rdx, 17
        xor     rax, rdx
        mov     rdx, rax
        shr     rdx, 8
        and     edx, 15
        add     edx, 97
        mov     esi, 32
        cmp     al, 25
        cmovb   edx, esi
        mov     esi, 92
        cmp     al, 5
        cmovb   edx, esi
        mov     esi, 34
        cmp     al, 4
        cmovb   edx, esi
        mov     esi, 10
        cmp     al, 3
        cmovb   edx, esi
        mov     [rdi + rcx], dl
        inc     rcx
        cmp     rcx, N
        jb      1b

        xor     ebx, ebx                        /* acc */
        xor     r15d, r15d                      /* r */
        lea     r14, [rip + txt]

#ifdef PLAIN
        mov     eax, 0x0a0a0a0a
        movd    xmm1, eax
        pshufd  xmm1, xmm1, 0
        mov     eax, 0x22222222
        movd    xmm2, eax
        pshufd  xmm2, xmm2, 0
        mov     eax, 0x5c5c5c5c
        movd    xmm3, eax
        pshufd  xmm3, xmm3, 0
        mov     eax, 0x20202020
        movd    xmm7, eax
        pshufd  xmm7, xmm7, 0
        lea     r13, [r14 + N]                  /* e */
2:      lea     r12, [r14 + r15]                /* at */
3:      cmp     r12, r13
        jae     4f
        mov     rsi, r12
        mov     rdi, r13
        call    find_byte
        lea     r12, [rax + 1]
        sub     rax, r14
        imul    rbx, rbx, 31
        add     rbx, rax
        jmp     3b
4:      lea     rsi, [r14 + r15]
        mov     rdi, r13
        movdqa  xmm9, xmm1
        call    count_byte
        movdqa  xmm1, xmm9
        imul    rbx, rbx, 31
        add     rbx, rax
        inc     r15
        cmp     r15, ROUNDS
        jb      2b
#else
        mov     eax, 10
        vmovd   xmm1, eax
        vpbroadcastb ymm1, xmm1
        mov     eax, 34
        vmovd   xmm2, eax
        vpbroadcastb ymm2, xmm2
        mov     eax, 92
        vmovd   xmm3, eax
        vpbroadcastb ymm3, xmm3
        mov     eax, 32
        vmovd   xmm10, eax
        vpbroadcastb ymm10, xmm10
        vpxor   xmm11, xmm11, xmm11
2:      mov     r12, r15                        /* at */
        /* every match of the next 64 bytes from one mask */
        .align 16
3:      vmovdqu ymm4, [r14 + r12]
        vmovdqu ymm5, [r14 + r12 + 32]
        vpcmpeqb ymm6, ymm4, ymm1
        vpcmpeqb ymm7, ymm4, ymm2
        vpcmpeqb ymm4, ymm4, ymm3
        vpcmpeqb ymm8, ymm5, ymm1
        vpcmpeqb ymm9, ymm5, ymm2
        vpcmpeqb ymm5, ymm5, ymm3
        vpor    ymm6, ymm6, ymm7
        vpor    ymm8, ymm8, ymm9
        vpor    ymm4, ymm4, ymm6
        vpor    ymm5, ymm5, ymm8
        vpmovmskb eax, ymm4
        vpmovmskb edx, ymm5
        shl     rdx, 32
        or      rax, rdx
        jz      5f
4:      tzcnt   rcx, rax
        add     rcx, r12
        mov     rdx, rbx
        shl     rbx, 5
        sub     rbx, rdx
        add     rbx, rcx
        blsr    rax, rax
        jnz     4b
5:      add     r12, 64
        cmp     r12, N
        jb      3b
        /* a search that finds nothing gives N: one more term unless the last byte matched */
        mov     al, [r14 + N - 1]
        cmp     al, 10
        je      6f
        cmp     al, 34
        je      6f
        cmp     al, 92
        je      6f
        imul    rbx, rbx, 31
        add     rbx, N
        /* the spaces: a byte counter in each lane, summed before it can overflow (255 steps) */
6:      mov     r12, r15
        vpxor   xmm12, xmm12, xmm12             /* the total, 4 qwords */
7:      vpxor   xmm4, xmm4, xmm4
        vpxor   xmm5, xmm5, xmm5
        mov     ecx, 255
8:      vpcmpeqb ymm6, ymm10, [r14 + r12]
        vpcmpeqb ymm7, ymm10, [r14 + r12 + 32]
        vpsubb  ymm4, ymm4, ymm6
        vpsubb  ymm5, ymm5, ymm7
        add     r12, 64
        cmp     r12, N
        jae     9f
        dec     ecx
        jnz     8b
9:      vpsadbw ymm4, ymm4, ymm11
        vpsadbw ymm5, ymm5, ymm11
        vpaddq  ymm12, ymm12, ymm4
        vpaddq  ymm12, ymm12, ymm5
        cmp     r12, N
        jb      7b
        vextracti128 xmm4, ymm12, 1
        vpaddq  xmm4, xmm4, xmm12
        vpsrldq xmm5, xmm4, 8
        vpaddq  xmm4, xmm4, xmm5
        vmovq   rax, xmm4
        imul    rbx, rbx, 31
        add     rbx, rax
        inc     r15
        cmp     r15, ROUNDS
        jb      2b
        vzeroupper
#endif

        /* 20 decimal digits of acc & INT64_MAX and a newline */
        mov     rax, rbx
        btr     rax, 63
        lea     rdi, [rip + outb]
        mov     byte ptr [rdi + 20], 10
        mov     ecx, 19
        mov     rbx, 10
10:     xor     edx, edx
        div     rbx
        add     dl, 48
        mov     [rdi + rcx], dl
        dec     ecx
        jns     10b
        mov     eax, 1
        mov     rsi, rdi
        mov     edi, 1
        mov     edx, 21
        syscall
        mov     eax, 60
        xor     edi, edi
        syscall

        .section .note.GNU-stack, "", @progbits
