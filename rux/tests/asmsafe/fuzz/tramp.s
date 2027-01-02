.intel_syntax noprefix
.text
# void tramp(void (*f)(void), uint64_t in[15], uint64_t out[6])
# in: rdi rsi rdx rcx r8 r9 rax r10 r11 rbx rbp r12 r13 r14 r15
.globl tramp
tramp:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    push rdx
    mov qword ptr [rip + fn], rdi
    mov rax, rsi
    mov rdi, [rax]
    mov rsi, [rax+8]
    mov rdx, [rax+16]
    mov rcx, [rax+24]
    mov r8, [rax+32]
    mov r9, [rax+40]
    mov r10, [rax+56]
    mov r11, [rax+64]
    mov rbx, [rax+72]
    mov rbp, [rax+80]
    mov r12, [rax+88]
    mov r13, [rax+96]
    mov r14, [rax+104]
    mov r15, [rax+112]
    mov rax, [rax+48]
    mov qword ptr [rip + own], rsp
    mov rsp, qword ptr [rip + stk]
    call qword ptr [rip + fn]
    mov rsp, qword ptr [rip + own]
    mov rax, qword ptr [rsp]
    mov [rax], rbx
    mov [rax+8], rbp
    mov [rax+16], r12
    mov [rax+24], r13
    mov [rax+32], r14
    mov [rax+40], r15
    pop rdx
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    cld
    ret
.data
fn: .quad 0
own: .quad 0
.globl stk
stk: .quad 0
.section .note.GNU-stack,"",@progbits
