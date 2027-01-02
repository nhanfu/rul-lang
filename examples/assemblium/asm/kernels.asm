; examples/assemblium/asm/kernels.asm: sha256_compress, chacha20_block and their two constants, copied without a change
; from src/net/tls13.asm of https://github.com/abedelez/assemblium at 67c98aa (MIT, Copyright (c) 2026 Assemblium
; Contributors, see ../LICENSE), to time them next to the Rux versions (../bench.sh).
; sha256_compress(rdi=state of 8 dwords, rsi=block of 64 bytes)
; chacha20_block(rdi=key of 32 bytes, esi=counter, rdx=nonce of 12 bytes, rcx=out of 64 bytes)

global sha256_compress
global chacha20_block

section .rodata
; SHA-256 round constants K[0..63]
align 4
sha256_k:
    dd 0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5
    dd 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5
    dd 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3
    dd 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174
    dd 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc
    dd 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da
    dd 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7
    dd 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967
    dd 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13
    dd 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85
    dd 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3
    dd 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070
    dd 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5
    dd 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3
    dd 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208
    dd 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2

; ChaCha20 constant "expand 32-byte k"
align 16
chacha20_sigma:
    dd 0x61707865, 0x3320646e, 0x79622d32, 0x6b206574

section .text

sha256_compress:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 264                ; W[64] (256B) + saved state_ptr (8B)
    mov [rsp + 256], rdi

    ; Load W[0..15] (big-endian -> host)
    xor ecx, ecx
.load_w:
    mov eax, [rsi + rcx*4]
    bswap eax
    mov [rsp + rcx*4], eax
    inc ecx
    cmp ecx, 16
    jb .load_w

    ; Expand W[16..63]
.expand_w:
    ; s0 = ror(W[i-15],7) ^ ror(W[i-15],18) ^ shr(W[i-15],3)
    mov eax, [rsp + rcx*4 - 60]
    mov edx, eax
    mov ebx, eax
    ror eax, 7
    ror edx, 18
    shr ebx, 3
    xor eax, edx
    xor eax, ebx                ; eax = s0

    ; s1 = ror(W[i-2],17) ^ ror(W[i-2],19) ^ shr(W[i-2],10)
    mov edx, [rsp + rcx*4 - 8]
    mov ebx, edx
    mov ebp, edx
    ror edx, 17
    ror ebx, 19
    shr ebp, 10
    xor edx, ebx
    xor edx, ebp                ; edx = s1

    add eax, [rsp + rcx*4 - 64] ; + W[i-16]
    add eax, [rsp + rcx*4 - 28] ; + W[i-7]
    add eax, edx                ; + s1
    mov [rsp + rcx*4], eax
    inc ecx
    cmp ecx, 64
    jb .expand_w

    ; Working variables: r8d=a, r9d=b, r10d=c, r11d=d, r12d=e, r13d=f, r14d=g, r15d=h
    mov r8d,  [rdi + 0]
    mov r9d,  [rdi + 4]
    mov r10d, [rdi + 8]
    mov r11d, [rdi + 12]
    mov r12d, [rdi + 16]
    mov r13d, [rdi + 20]
    mov r14d, [rdi + 24]
    mov r15d, [rdi + 28]

    lea rbp, [rel sha256_k]
    xor ecx, ecx
.round:
    ; S1 = ror(e,6) ^ ror(e,11) ^ ror(e,25)
    mov eax, r12d
    mov edx, r12d
    mov ebx, r12d
    ror eax, 6
    ror edx, 11
    ror ebx, 25
    xor eax, edx
    xor eax, ebx

    ; ch = ((f ^ g) & e) ^ g
    mov edx, r13d
    xor edx, r14d
    and edx, r12d
    xor edx, r14d

    ; temp1 (ebx) = h + S1 + ch + K[i] + W[i]
    lea ebx, [r15d + eax]
    add ebx, edx
    add ebx, [rbp + rcx*4]
    add ebx, [rsp + rcx*4]

    ; S0 = ror(a,2) ^ ror(a,13) ^ ror(a,22)
    mov eax, r8d
    mov edx, r8d
    mov esi, r8d
    ror eax, 2
    ror edx, 13
    ror esi, 22
    xor eax, edx
    xor eax, esi

    ; maj = (a & b) | (c & (a | b))
    mov edx, r8d
    or  edx, r9d
    and edx, r10d
    mov esi, r8d
    and esi, r9d
    or  edx, esi

    ; temp2 (eax) = S0 + maj
    add eax, edx

    ; Shift registers
    mov r15d, r14d              ; h = g
    mov r14d, r13d              ; g = f
    mov r13d, r12d              ; f = e
    lea r12d, [r11d + ebx]      ; e = d + temp1
    mov r11d, r10d              ; d = c
    mov r10d, r9d               ; c = b
    mov r9d,  r8d               ; b = a
    lea r8d,  [ebx + eax]       ; a = temp1 + temp2

    inc ecx
    cmp ecx, 64
    jb .round

    ; Add back to state
    mov rdi, [rsp + 256]
    add [rdi + 0],  r8d
    add [rdi + 4],  r9d
    add [rdi + 8],  r10d
    add [rdi + 12], r11d
    add [rdi + 16], r12d
    add [rdi + 20], r13d
    add [rdi + 24], r14d
    add [rdi + 28], r15d

    add rsp, 264
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

chacha20_block:
    ; Load 4x4 state matrix into xmm0..xmm3
    movdqa xmm0, [rel chacha20_sigma]
    movdqu xmm1, [rdi]
    movdqu xmm2, [rdi + 16]
    movd   xmm3, esi
    movd   xmm8, [rdx]
    movq   xmm9, [rdx + 4]
    punpckldq  xmm3, xmm8
    punpcklqdq xmm3, xmm9

    ; Save initial state in xmm4..xmm7
    movdqa xmm4, xmm0
    movdqa xmm5, xmm1
    movdqa xmm6, xmm2
    movdqa xmm7, xmm3

    ; 10 double rounds (20 rounds)
    mov eax, 10
.rounds:
    call .qr                    ; Column round
    pshufd xmm1, xmm1, 0x39     ; Diagonal align: rotl1, rot2, rotr1
    pshufd xmm2, xmm2, 0x4E
    pshufd xmm3, xmm3, 0x93
    call .qr                    ; Diagonal round
    pshufd xmm1, xmm1, 0x93     ; Un-align back to columns
    pshufd xmm2, xmm2, 0x4E
    pshufd xmm3, xmm3, 0x39
    dec eax
    jnz .rounds

    ; Add initial state and store 64 bytes
    paddd  xmm0, xmm4
    paddd  xmm1, xmm5
    paddd  xmm2, xmm6
    paddd  xmm3, xmm7

    movdqu [rcx],      xmm0
    movdqu [rcx + 16], xmm1
    movdqu [rcx + 32], xmm2
    movdqu [rcx + 48], xmm3
    ret

.qr:
    ; 4 parallel quarter-rounds on (xmm0, xmm1, xmm2, xmm3), scratch xmm8
    paddd   xmm0, xmm1
    pxor    xmm3, xmm0
    pshuflw xmm3, xmm3, 0xB1    ; rotl32(d, 16)
    pshufhw xmm3, xmm3, 0xB1

    paddd   xmm2, xmm3
    pxor    xmm1, xmm2
    movdqa  xmm8, xmm1
    pslld   xmm1, 12            ; rotl32(b, 12)
    psrld   xmm8, 20
    por     xmm1, xmm8

    paddd   xmm0, xmm1
    pxor    xmm3, xmm0
    movdqa  xmm8, xmm3
    pslld   xmm3, 8             ; rotl32(d, 8)
    psrld   xmm8, 24
    por     xmm3, xmm8

    paddd   xmm2, xmm3
    pxor    xmm1, xmm2
    movdqa  xmm8, xmm1
    pslld   xmm1, 7             ; rotl32(b, 7)
    psrld   xmm8, 25
    por     xmm1, xmm8
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
