# selfhost/rt/sys.S: Linux syscall runtime routines that selfhost/x64.rul copies into every
# executable (as the byte string K_RTSYS). They follow the Rust AOT backend (src/aot.rs,
# Linux path) result for result: same checks, same order, same negative errno values.
#
# Calling convention: the node code stores the operands at [r15 + ARG0..ARG6] and does
# `call rt_base + entry`; the result comes back in rax. Routines may clobber every register
# except rsp, rbp and r15. Runtime block (r15): [48] capability mask, [56] virtual fd table
# pointer (0 when the program opens no files), [64 + 32*slot] region (base, len, ...),
# [4096] path scratch (NUL-terminated copy), [8192] virtual fd table: 1024 x (os_fd i32,
# tag i32); tag low 4 bits = kind (1 file, 2 socket, 3 epoll, 4 eventfd), 0x10 can read,
# 0x20 can write, 0 free, 0x80000000 being claimed.
#
# Rebuild the byte string with selfhost/rt/mkblob.sh after editing this file.

        .intel_syntax noprefix
        .text
        .set CAP, 48
        .set VFD, 56
        .set A0, 2304
        .set A1, 2312
        .set A2, 2320
        .set A3, 2328
        .set A4, 2336
        .set A5, 2344
        .set A6, 2352
        .set STB, 2368
        .set PATH, 4096

rt_base:

# desc: rax = slot -> r9 = &region descriptor, rbx = base, r8 = len
rt_desc:
        shl rax, 5
        lea r9, [r15 + rax + 64]
        mov rbx, [r9]
        mov r8, [r9 + 8]
        ret

# slice: r12 = offset, r13 = length, r8 = region length; exit 71 unless it fits
rt_slice:
        test r12, r12
        js 1f
        test r13, r13
        js 1f
        mov r9, r12
        add r9, r13
        jc 1f
        cmp r9, r8
        ja 1f
        ret
1:      mov edi, 71
        mov eax, 60
        syscall

# path: copy rbx[r12 .. r12+r13] to [r15+PATH] with a NUL; rax = 0, -2, -36 or -22
rt_path:
        test r13, r13
        jz 3f
        cmp r13, 4096
        jae 4f
        mov rsi, rbx
        add rsi, r12
        lea rdi, [r15 + PATH]
        xor ecx, ecx
1:      cmp rcx, r13
        jae 2f
        movzx eax, byte ptr [rsi + rcx]
        test al, al
        jz 5f
        mov [rdi + rcx], al
        inc rcx
        jmp 1b
2:      mov byte ptr [rdi + rcx], 0
        xor eax, eax
        ret
3:      mov rax, -2
        ret
4:      mov rax, -36
        ret
5:      mov rax, -22
        ret

# dirfd: rdi = dirfd, path at [r15+PATH] -> rdi = os dirfd; rax = 0, -9 or -20
rt_dirfd:
        cmp byte ptr [r15 + PATH], '/'
        je 1f
        cmp rdi, -100
        je 1f
        test rdi, rdi
        js 2f
        cmp rdi, 2
        jbe 3f
        mov rcx, [r15 + VFD]
        test rcx, rcx
        jz 2f
        cmp rdi, 1024
        jae 2f
        lea rcx, [rcx + rdi*8]
        mov eax, [rcx + 4]
        test eax, eax
        jle 2f
        and eax, 15
        cmp eax, 1
        jne 3f
        movsxd rdi, dword ptr [rcx]
1:      xor eax, eax
        ret
2:      mov rax, -9
        ret
3:      mov rax, -20
        ret

# fdent: r14 = fd >= 3 -> rcx = &entry, eax = tag, edx = kind; rax = -9 (bad fd) or tag > 0
rt_fdent:
        mov rcx, [r15 + VFD]
        test rcx, rcx
        jz 1f
        cmp r14, 1024
        jae 1f
        lea rcx, [rcx + r14*8]
        mov eax, [rcx + 4]
        test eax, eax
        jle 1f
        mov edx, eax
        and edx, 15
        ret
1:      mov rax, -9
        ret

# SysRead: A0 fd, A1 offset, A2 length, A3 region slot
        .globl rt_read
rt_read:
        mov rax, [r15 + A3]
        call rt_desc
        mov r12, [r15 + A1]
        mov r13, [r15 + A2]
        call rt_slice
        mov r14, [r15 + A0]
        test r14, r14
        js .Lr_ebadf
        cmp r14, 1
        je .Lr_ebadf
        cmp r14, 2
        je .Lr_ebadf
        test r14, r14
        jnz 1f
        test qword ptr [r15 + CAP], 0x100
        jz .Lr_eperm
        xor edi, edi
        jmp .Lr_do
1:      test qword ptr [r15 + CAP], 0x50
        jz .Lr_eperm
        call rt_fdent
        test eax, eax
        js .Lr_ret
        test qword ptr [r15 + CAP], 0x10
        jnz 2f
        cmp edx, 1
        je .Lr_eperm
2:      test qword ptr [r15 + CAP], 0x40
        jnz 3f
        cmp edx, 2
        je .Lr_eperm
        cmp edx, 4
        je .Lr_eperm
3:      cmp edx, 3
        jne 4f
        test qword ptr [r15 + CAP], 0x40
        jz .Lr_eperm
        jmp .Lr_einval
4:      test al, 0x10
        jz .Lr_ebadf
        movsxd rdi, dword ptr [rcx]
.Lr_do: mov rsi, rbx
        add rsi, r12
        mov rdx, r13
5:      xor eax, eax
        syscall
        cmp rax, -4
        je 5b
.Lr_ret:
        ret
.Lr_ebadf:
        mov rax, -9
        ret
.Lr_einval:
        mov rax, -22
        ret
.Lr_eperm:
        mov rax, -1
        ret

# SysWrite: A0 fd, A1 offset, A2 length, A3 region slot
        .globl rt_write
rt_write:
        mov rax, [r15 + A3]
        call rt_desc
        mov r12, [r15 + A1]
        mov r13, [r15 + A2]
        call rt_slice
        mov r14, [r15 + A0]
        cmp r14, 0
        jle .Lr_ebadf
        cmp r14, 2
        jg 1f
        test qword ptr [r15 + CAP], 0x100
        jz .Lr_eperm
        mov rdi, r14
        jmp 6f
1:      test qword ptr [r15 + CAP], 0x60
        jz .Lr_eperm
        call rt_fdent
        test eax, eax
        js .Lr_ret
        test qword ptr [r15 + CAP], 0x20
        jnz 2f
        cmp edx, 1
        je .Lr_eperm
2:      test qword ptr [r15 + CAP], 0x40
        jnz 3f
        cmp edx, 2
        je .Lr_eperm
        cmp edx, 4
        je .Lr_eperm
3:      cmp edx, 3
        jne 4f
        test qword ptr [r15 + CAP], 0x40
        jz .Lr_eperm
        jmp .Lr_einval
4:      test al, 0x20
        jz .Lr_ebadf
        movsxd rdi, dword ptr [rcx]
        test qword ptr [r15 + CAP], 0x40
        jz 6f
        cmp edx, 2
        je 8f
6:      mov rsi, rbx
        add rsi, r12
        mov rdx, r13
7:      mov eax, 1
        syscall
        cmp rax, -4
        je 7b
        ret
8:      mov rsi, rbx
        add rsi, r12
        mov rdx, r13
        mov r10d, 0x4000
        xor r8d, r8d
        xor r9d, r9d
9:      mov eax, 44
        syscall
        cmp rax, -4
        je 9b
        ret

# SysOpenAt: A0 dirfd, A1 path offset, A2 path length, A3 flags, A4 mode, A5 path slot
        .globl rt_openat
rt_openat:
        mov rax, [r15 + A5]
        call rt_desc
        mov r12, [r15 + A1]
        mov r13, [r15 + A2]
        call rt_slice
        mov r14, [r15 + A3]
        mov rax, ~0x90ec3
        test r14, rax
        jnz .Lr_einval
        mov rax, r14
        and eax, 3
        cmp eax, 3
        je .Lr_einval
        test qword ptr [r15 + CAP], 0x10
        jnz 1f
        test al, 1
        jz .Lr_eperm
1:      test qword ptr [r15 + CAP], 0x20
        jnz 2f
        test eax, eax
        jnz .Lr_eperm
        test r14, 0x640
        jnz .Lr_eperm
2:      call rt_path
        test rax, rax
        jnz .Lr_ret
        mov rdi, [r15 + A0]
        call rt_dirfd
        test rax, rax
        jnz .Lr_ret
        lea rsi, [r15 + PATH]
        mov r8d, 3
        mov rcx, [r15 + VFD]
        add rcx, 24
3:      mov eax, [rcx + 4]
        test eax, eax
        jnz 4f
        mov edx, 0x80000000
        lock cmpxchg [rcx + 4], edx
        jz 5f
4:      add rcx, 8
        inc r8
        cmp r8, 1024
        jb 3b
        mov rax, -24
        ret
5:      mov rdx, r14
        or rdx, 0x80000
        mov r10, [r15 + A4]
        and r10, 0xFFF
6:      mov eax, 257
        syscall
        cmp rax, -4
        je 6b
        test rax, rax
        js 9f
        cmp rax, 3
        jae 7f
        mov r9, rax
        mov rdi, r9
        mov esi, 1030
        mov edx, 3
        mov eax, 72
        syscall
        mov r10, rax
        mov rdi, r9
        mov eax, 3
        syscall
        mov rax, r10
        test rax, rax
        js 9f
7:      mov edx, 1
        mov rcx, r14
        and ecx, 3
        test cl, 1
        jnz 8f
        or edx, 0x10
8:      test ecx, ecx
        jz 10f
        or edx, 0x20
10:     mov rcx, [r15 + VFD]
        lea rcx, [rcx + r8*8]
        mov [rcx], eax
        mov [rcx + 4], edx
        mov rax, r8
        ret
9:      mov rcx, [r15 + VFD]
        lea rcx, [rcx + r8*8]
        mov dword ptr [rcx + 4], 0
        ret

# SysClose: A0 fd
        .globl rt_close
rt_close:
        mov rdi, [r15 + A0]
        test rdi, rdi
        js .Lr_ebadf
        cmp rdi, 2
        jbe .Lr_eperm
        mov rcx, [r15 + VFD]
        test rcx, rcx
        jz .Lr_ebadf
        cmp rdi, 1024
        jae .Lr_ebadf
        lea rcx, [rcx + rdi*8]
1:      mov rax, [rcx]
        mov rdx, rax
        sar rdx, 32
        test edx, edx
        jle .Lr_ebadf
        xor esi, esi
        lock cmpxchg [rcx], rsi
        jnz 1b
        movsxd rdi, eax
        mov eax, 3
        syscall
        cmp rax, -4
        jne 2f
        xor eax, eax
2:      ret

# SysStat: A0 fd or dirfd, A1 out offset, A2 path offset, A3 path length, A4 flags,
# A5 path slot (-1: fd mode), A6 out slot
        .globl rt_stat
rt_stat:
        mov rax, [r15 + A5]
        test rax, rax
        js 1f
        call rt_desc
        mov r12, [r15 + A2]
        mov r13, [r15 + A3]
        call rt_slice
1:      mov rax, [r15 + A6]
        call rt_desc
        mov r12, [r15 + A1]
        mov r13d, 8
        call rt_slice
        mov rax, [r15 + A5]
        test rax, rax
        js 3f
        call rt_desc
        mov r12, [r15 + A2]
        mov r13, [r15 + A3]
        mov r14, [r15 + A4]
        mov rax, ~0x100
        test r14, rax
        jnz .Lr_einval
        call rt_path
        test rax, rax
        jnz .Lr_ret
        mov rdi, [r15 + A0]
        call rt_dirfd
        test rax, rax
        jnz .Lr_ret
        lea rsi, [r15 + PATH]
        lea rdx, [r15 + STB]
        mov r10, r14
2:      mov eax, 262
        syscall
        cmp rax, -4
        je 2b
        jmp 5f
3:      mov rax, [r15 + A4]
        test rax, rax
        jnz .Lr_einval
        mov r14, [r15 + A0]
        cmp r14, 3
        jl .Lr_ebadf
        call rt_fdent
        test eax, eax
        js .Lr_ret
        cmp edx, 1
        jne .Lr_ebadf
        movsxd rdi, dword ptr [rcx]
        lea rsi, [r15 + STB]
4:      mov eax, 5
        syscall
        cmp rax, -4
        je 4b
5:      test rax, rax
        js .Lr_ret
        mov rax, [r15 + A6]
        call rt_desc
        mov rcx, [r15 + A1]
        lea rdi, [rbx + rcx*8]
        lea rsi, [r15 + STB]
        mov rax, [rsi + 48]
        mov [rdi], rax
        mov eax, [rsi + 24]
        mov [rdi + 8], rax
        mov rax, [rsi + 88]
        mov [rdi + 16], rax
        mov rax, [rsi + 96]
        mov [rdi + 24], rax
        mov rax, [rsi + 8]
        mov [rdi + 32], rax
        mov rax, [rsi]
        mov [rdi + 40], rax
        mov rax, [rsi + 16]
        mov [rdi + 48], rax
        mov eax, [rsi + 28]
        shl rax, 32
        mov edx, [rsi + 32]
        or rax, rdx
        mov [rdi + 56], rax
        xor eax, eax
        ret

# SysClockGettime: A0 clock id
        .globl rt_clock
rt_clock:
        mov rdi, [r15 + A0]
        cmp rdi, 1
        ja .Lr_einval
        lea rsi, [r15 + STB]
        mov eax, 228
        syscall
        test rax, rax
        js .Lr_ret
        mov rax, [r15 + STB]
        imul rax, rax, 1000000000
        add rax, [r15 + STB + 8]
        ret
