/* hasher of examples/ftlc by hand, x86-64 Linux, no libc. Needs BMI2 (mulx, rorx) and SSE4.1.
 *
 * Same input, same work and same output as ../hasher.rux and ../cpp/main.cpp: 60 passes over 1 MiB that
 * hash it in pieces of 1 to 48 bytes (FTLC's Ftl::hash128).
 *
 *   gcc -nostdlib -static -no-pie hasher.S
 *
 * The state is two 64 bit words that stay in registers, and each step is a 64 x 64 -> 128 bit multiply,
 * which x86 has only as a scalar instruction. The one vector step is the zero-padded last block.
 */
        .intel_syntax noprefix

#define N 1048576
#define ROUNDS 60

        .section .rodata
        .align 16
MASK:   .byte -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1
        .byte 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
HK0:     .quad 0xa0761d6478bd642f
HK1:     .quad 0xe7037ed1a0b428db
HK2:     .quad 0x8ebc6af09c88c6e3
HK3:     .quad 0x589965cc75374cc3

        .bss
        .align 64
txt:    .skip N + 16                    /* the last block is read whole, then cut with MASK */
outb:   .skip 32

        .text
        .globl _start
_start:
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
        mov     [rdi + rcx], al
        inc     rcx
        cmp     rcx, N
        jb      1b

        /* r14 = txt, r15 = acc, rbx = at, rbp = k, edi = r, rsi = n, rcx = p, r8 = a, r9 = b */
        lea     r14, [rip + txt]
        xor     r15d, r15d
        xor     edi, edi
2:      xor     ebx, ebx
        mov     ebp, edi
        .align 16
3:      /* n = 1 + (txt[at] + k) % 48, cut at the end */
        movzx   eax, byte ptr [r14 + rbx]
        add     eax, ebp
        mov     edx, eax
        shr     edx, 4
        mov     esi, 0xAAAAAAAB
        imul    rdx, rsi
        shr     rdx, 33                         /* (x / 16) / 3 = x / 48 */
        lea     edx, [rdx + 2 * rdx]
        shl     edx, 4
        sub     eax, edx
        lea     esi, [rax + 1]
        mov     eax, N
        sub     eax, ebx
        cmp     eax, esi
        cmovb   esi, eax

        lea     rcx, [r14 + rbx]
        add     rbx, rsi
        inc     ebp
        movabs  r8, 0x243f6a8885a308d3
        movabs  r9, 0x13198a2e03707344
        mov     r10d, esi
        shr     r10d, 4
        jz      5f
4:      mov     rdx, [rcx]
        mov     rax, [rcx + 8]
        xor     rdx, r8                         /* s */
        xor     rax, r9                         /* t */
        mulx    r11, r12, rax                   /* r11:r12 = s * t */
        rorx    r8, rax, 41                     /* rotl t, 23 */
        rorx    r9, rdx, 27                     /* rotl s, 37 */
        add     r8, r12
        add     r9, r11
        add     rcx, 16
        dec     r10d
        jnz     4b
5:      /* the last block: the 0 to 15 bytes left, the rest zero */
        mov     eax, esi
        and     eax, 15
        neg     rax
        movdqu  xmm0, [rcx]
        movdqu  xmm1, [rax + MASK + 16]
        pand    xmm0, xmm1
        movq    rax, xmm0                       /* x */
        pextrq  r10, xmm0, 1                    /* y */

        mov     rdx, r8                         /* a = mum(a ^ x ^ k2, y ^ len ^ k3) */
        xor     rdx, rax
        xor     rdx, [rip + HK2]
        mov     r11, r10
        xor     r11, rsi
        xor     r11, [rip + HK3]
        mulx    r8, r11, r11
        xor     r8, r11
        mov     rdx, r9                         /* b = mum(b ^ y ^ k0, x ^ (len << 1) ^ k1) */
        xor     rdx, r10
        xor     rdx, [rip + HK0]
        lea     r11, [rsi + rsi]
        xor     r11, rax
        xor     r11, [rip + HK1]
        mulx    r9, r11, r11
        xor     r9, r11
        mov     rdx, r8                         /* lo = mum(a ^ k1, b ^ k2) */
        xor     rdx, [rip + HK1]
        mov     r11, r9
        xor     r11, [rip + HK2]
        mulx    rax, r11, r11
        xor     rax, r11
        mov     rdx, r9                         /* hi = mum(b ^ k3, a ^ lo ^ k0) */
        xor     rdx, [rip + HK3]
        mov     r11, r8
        xor     r11, rax
        xor     r11, [rip + HK0]
        mulx    r10, r11, r11
        xor     r10, r11
        rol     r10, 1

        xor     r15, rax                        /* acc = (acc ^ lo ^ rotl(hi, 1)) * prime */
        xor     r15, r10
        movabs  rax, 1099511628211
        imul    r15, rax
        cmp     rbx, N
        jb      3b
        inc     edi
        cmp     edi, ROUNDS
        jb      2b

        mov     rax, r15
        btr     rax, 63
        lea     rdi, [rip + outb]
        mov     byte ptr [rdi + 20], 10
        mov     ecx, 19
        mov     rbx, 10
6:      xor     edx, edx
        div     rbx
        add     dl, 48
        mov     [rdi + rcx], dl
        dec     ecx
        jns     6b
        mov     eax, 1
        mov     rsi, rdi
        mov     edi, 1
        mov     edx, 21
        syscall
        mov     eax, 60
        xor     edi, edi
        syscall

        .section .note.GNU-stack, "", @progbits
