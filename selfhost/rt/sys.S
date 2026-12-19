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
        # stat / clock buffer (144 bytes): between the epoll event buffer (EVB, 64 * 12 bytes) and NSC, clear
        # of the channel and task words at 2400..2431
        .set STB, 3392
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
.Lr_do: mov esi, 1
        mov rdx, -1
        call rt_wait_fd
        mov rsi, rbx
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
        and edx, 15
        cmp edx, 4
        jne 3f
        call rt_chan_unbind
3:      mov eax, 3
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

# ---- sockets, epoll (mirrors src/aot.rs emit_sc_sys_* on Linux; same checks, order and errno)
# Argument block: A0..A7 (2304..2360). Scratch: EVB (epoll events, 64 x 12 bytes), NSC (16 bytes:
# sockaddr length, poll and getsockopt buffers; NSC+16 address pointer, +24 send flag, +32 payload).

        .set A7, 2360
        .set EVB, 2560
        .set NSC, 3584

.Lr_enotsock:
        mov rax, -88
        ret
.Lr_eafn:
        mov rax, -97
        ret
.Lr_emfile:
        mov rax, -24
        ret
.Lr_enoprotoopt:
        mov rax, -92
        ret
.Lr_eopnotsupp:
        mov rax, -95
        ret

# rt_region: rax = slot, r12 = offset, r13 = length -> rbx = region base; exit 71 unless it fits
rt_region:
        call rt_desc
        call rt_slice
        ret

# rt_ent: r14 = guest fd >= 3 -> rax = 0 with rdi = os fd, r11d = tag, edx = kind, rcx = &entry;
# rax = -9 when the fd is not allocated
rt_ent:
        mov rcx, [r15 + VFD]
        test rcx, rcx
        jz 1f
        cmp r14, 1024
        jae 1f
        lea rcx, [rcx + r14*8]
        mov r11d, [rcx + 4]
        test r11d, r11d
        jle 1f
        mov edx, r11d
        and edx, 15
        movsxd rdi, dword ptr [rcx]
        xor eax, eax
        ret
1:      mov rax, -9
        ret

# rt_valloc: claim the lowest free guest fd in 3..1023 -> r8 (rax = 0), or rax = -24
rt_valloc:
        mov r8d, 3
        mov rcx, [r15 + VFD]
        add rcx, 24
1:      mov eax, [rcx + 4]
        test eax, eax
        jnz 2f
        mov edx, 0x80000000
        lock cmpxchg dword ptr [rcx + 4], edx
        jz 3f
2:      add rcx, 8
        inc r8
        cmp r8, 1024
        jb 1b
        mov rax, -24
        ret
3:      xor eax, eax
        ret

# rt_vfree: release the claimed guest fd in r8 (rax preserved)
rt_vfree:
        mov rcx, [r15 + VFD]
        lea rcx, [rcx + r8*8]
        mov dword ptr [rcx + 4], 0
        ret

# rt_vfd_reset: close every guest descriptor that is still open (VFD entries 3..1023 with a positive tag)
# and clear the table; a shared object runs it when an export returns or traps, so no descriptor of
# the call outlives it and descriptors of the host are never touched
rt_vfd_reset:
        mov rcx, [r15 + VFD]
        test rcx, rcx
        jz 3f
        mov r8d, 3
1:      mov rax, [rcx + r8*8]
        mov rdx, rax
        sar rdx, 32
        test edx, edx
        jle 2f
        push rcx
        push r8
        movsxd rdi, eax
        mov eax, 3
        syscall
        pop r8
        pop rcx
2:      mov qword ptr [rcx + r8*8], 0
        inc r8
        cmp r8, 1024
        jb 1b
3:      ret

# rt_relocate: os fd in rax; a descriptor below 3 moves to >= 3 (F_DUPFD_CLOEXEC), old one closed
rt_relocate:
        cmp rax, 3
        jae 1f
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
1:      ret

# rt_sockaddr_chk: rsi = address, rdx = length, r11d = tag -> rax = 0, or -22 (EINVAL)
rt_sockaddr_chk:
        test r11d, 0x40
        jnz 1f
        cmp rdx, 16
        jne 2f
        movzx ecx, word ptr [rsi]
        cmp ecx, 2
        jne 2f
        xor eax, eax
        ret
1:      cmp rdx, 28
        jne 2f
        movzx ecx, word ptr [rsi]
        cmp ecx, 10
        jne 2f
        xor eax, eax
        ret
2:      mov rax, -22
        ret

# SysSocket: A0 domain, A1 type, A2 flags
        .globl rt_socket
rt_socket:
        mov r12, [r15 + A0]
        cmp r12, 2
        je 1f
        cmp r12, 10
        jne .Lr_eafn
1:      mov r14, [r15 + A2]
        mov rax, -526337
        test r14, rax
        jnz .Lr_einval
        mov r13, [r15 + A1]
        mov rbx, r13
        and rbx, rax
        cmp rbx, 1
        je 2f
        cmp rbx, 2
        jne .Lr_einval
2:      call rt_valloc
        test rax, rax
        js .Lr_ret
        mov rdi, r12
        mov rsi, r13
        or rsi, r14
        or rsi, 0x80000
        xor edx, edx
        mov eax, 41
        syscall
        test rax, rax
        js 3f
        call rt_relocate
        test rax, rax
        js .Lr_ret
        mov edx, 0x32
        cmp r12, 10
        jne 4f
        or edx, 0x40
4:      cmp rbx, 2
        jne 5f
        or edx, 0x80
5:      mov rcx, [r15 + VFD]
        lea rcx, [rcx + r8*8]
        mov [rcx], eax
        mov [rcx + 4], edx
        mov rax, r8
        ret
3:      call rt_vfree
        ret

# SysSetsockopt: A0 fd, A1 option (1 SO_REUSEADDR, 2 TCP_NODELAY, 3 SO_REUSEPORT), A2 value
        .globl rt_setsockopt
rt_setsockopt:
        mov r14, [r15 + A0]
        test r14, r14
        js .Lr_ebadf
        cmp r14, 2
        jbe .Lr_enotsock
        call rt_ent
        test rax, rax
        js .Lr_ret
        cmp edx, 2
        jne .Lr_enotsock
        mov rcx, [r15 + A1]
        cmp rcx, 1
        jne 1f
        mov esi, 1
        mov edx, 2
        jmp 3f
1:      cmp rcx, 2
        jne 2f
        test r11d, 0x80
        jnz .Lr_eopnotsupp
        mov esi, 6
        mov edx, 1
        jmp 3f
2:      cmp rcx, 3
        jne .Lr_enoprotoopt
        mov esi, 1
        mov edx, 15
3:      mov rax, [r15 + A2]
        xor ecx, ecx
        test rax, rax
        setne cl
        lea r10, [r15 + NSC]
        mov [r10], ecx
        mov r8d, 4
        mov eax, 54
        syscall
        ret

# SysBind / SysConnect: A0 fd, A1 address offset, A2 length, A3 address slot
        .globl rt_bind
rt_bind:
        mov rax, [r15 + A3]
        mov r12, [r15 + A1]
        mov r13, [r15 + A2]
        call rt_region
        mov r14, [r15 + A0]
        test r14, r14
        js .Lr_ebadf
        cmp r14, 2
        jbe .Lr_enotsock
        call rt_ent
        test rax, rax
        js .Lr_ret
        cmp edx, 2
        jne .Lr_enotsock
        mov rsi, rbx
        add rsi, r12
        mov rdx, r13
        call rt_sockaddr_chk
        test rax, rax
        jnz .Lr_ret
        mov rsi, rbx
        add rsi, r12
        mov rdx, r13
        mov eax, 49
        syscall
        ret

        .globl rt_connect
rt_connect:
        mov rax, [r15 + A3]
        mov r12, [r15 + A1]
        mov r13, [r15 + A2]
        call rt_region
        mov r14, [r15 + A0]
        test r14, r14
        js .Lr_ebadf
        cmp r14, 2
        jbe .Lr_enotsock
        call rt_ent
        test rax, rax
        js .Lr_ret
        cmp edx, 2
        jne .Lr_enotsock
        mov rsi, rbx
        add rsi, r12
        mov rdx, r13
        call rt_sockaddr_chk
        test rax, rax
        jnz .Lr_ret
        mov rsi, rbx
        add rsi, r12
        mov rdx, r13
1:      mov eax, 42
        syscall
        cmp rax, -4
        je 1b
        cmp rax, -115
        jne 9f
        # EINPROGRESS: wait for POLLOUT (poll, retry on EINTR), then SO_ERROR decides the result
        mov r12, rdi
        lea rdi, [r15 + NSC]
        mov [rdi], r12d
        mov dword ptr [rdi + 4], 4
        mov esi, 1
        mov rdx, -1
2:      mov eax, 7
        syscall
        cmp rax, -4
        je 2b
        test rax, rax
        js 9f
        mov rdi, r12
        mov esi, 1
        mov edx, 4
        lea r10, [r15 + NSC + 8]
        lea r8, [r15 + NSC + 12]
        mov dword ptr [r10], 0
        mov dword ptr [r8], 4
        mov eax, 55
        syscall
        test rax, rax
        js 9f
        movsxd rax, dword ptr [r10]
        neg rax
9:      ret

# SysListen: A0 fd, A1 backlog
        .globl rt_listen
rt_listen:
        mov r14, [r15 + A0]
        test r14, r14
        js .Lr_ebadf
        cmp r14, 2
        jbe .Lr_enotsock
        call rt_ent
        test rax, rax
        js .Lr_ret
        cmp edx, 2
        jne .Lr_enotsock
        mov rsi, [r15 + A1]
        mov eax, 50
        syscall
        ret

# SysGetsockname: A0 fd, A1 address offset, A2 max length, A3 address slot
        .globl rt_getsockname
rt_getsockname:
        mov rax, [r15 + A3]
        mov r12, [r15 + A1]
        mov r13, [r15 + A2]
        call rt_region
        mov r14, [r15 + A0]
        test r14, r14
        js .Lr_ebadf
        cmp r14, 2
        jbe .Lr_enotsock
        call rt_ent
        test rax, rax
        js .Lr_ret
        cmp edx, 2
        jne .Lr_enotsock
        mov ecx, 16
        test r11d, 0x40
        jz 1f
        mov ecx, 28
1:      cmp r13, rcx
        jb .Lr_einval
        mov rsi, rbx
        add rsi, r12
        lea rdx, [r15 + NSC]
        mov [rdx], ecx
        mov eax, 51
        syscall
        test rax, rax
        js .Lr_ret
        lea rcx, [r15 + NSC]
        mov eax, [rcx]
        ret

# SysAccept: A0 listening fd, A1 address offset, A2 flags, A3 address slot, A4 1 when the address is given
        .globl rt_accept
rt_accept:
        cmp qword ptr [r15 + A4], 0
        je 1f
        mov rax, [r15 + A3]
        mov r12, [r15 + A1]
        mov r13, 28
        call rt_region
        lea rax, [rbx + r12]
        mov [r15 + NSC + 16], rax
1:      mov r14, [r15 + A2]
        mov rax, -526337
        test r14, rax
        jnz .Lr_einval
        mov r14, [r15 + A0]
        test r14, r14
        js .Lr_ebadf
        cmp r14, 2
        jbe .Lr_enotsock
        call rt_ent
        test rax, rax
        js .Lr_ret
        cmp edx, 2
        jne .Lr_enotsock
        mov r13d, r11d
        mov r14, rdi
        mov esi, 1
        mov rdx, -1
        call rt_wait_fd
        call rt_valloc
        test rax, rax
        js .Lr_ret
        mov rdi, r14
        cmp qword ptr [r15 + A4], 0
        je 2f
        mov rsi, [r15 + NSC + 16]
        lea rdx, [r15 + NSC]
        mov dword ptr [rdx], 28
        jmp 3f
2:      xor esi, esi
        xor edx, edx
3:      mov r10, [r15 + A2]
        or r10, 0x80000
        mov eax, 288
        syscall
        cmp rax, -4
        je 3b
        test rax, rax
        js 5f
        cmp qword ptr [r15 + A4], 0
        je 4f
        cmp dword ptr [r15 + NSC], 28
        jae 4f
        mov rdx, [r15 + NSC + 16]
        mov qword ptr [rdx + 16], 0
        mov dword ptr [rdx + 24], 0
4:      call rt_relocate
        test rax, rax
        js .Lr_ret
        mov edx, r13d
        and edx, 0x40
        or edx, 0x32
        mov rcx, [r15 + VFD]
        lea rcx, [rcx + r8*8]
        mov [rcx], eax
        mov [rcx + 4], edx
        mov rax, r8
        ret
5:      call rt_vfree
        ret

# SysSendTo (flag 1) / SysRecvFrom (flag 0): A0 fd, A1 payload offset, A2 payload length, A3 payload
# slot, A4 1 when the address is given, A5 address slot, A6 address offset, A7 address length
        .globl rt_sendto
rt_sendto:
        mov qword ptr [r15 + NSC + 24], 1
        jmp rt_sr
        .globl rt_recvfrom
rt_recvfrom:
        mov qword ptr [r15 + NSC + 24], 0
rt_sr:
        mov rax, [r15 + A3]
        mov r12, [r15 + A1]
        mov r13, [r15 + A2]
        call rt_region
        lea rax, [rbx + r12]
        mov [r15 + NSC + 32], rax
        cmp qword ptr [r15 + A4], 0
        je 1f
        mov rax, [r15 + A5]
        mov r12, [r15 + A6]
        mov r13, [r15 + A7]
        call rt_region
        lea rax, [rbx + r12]
        mov [r15 + NSC + 16], rax
1:      mov r14, [r15 + A0]
        test r14, r14
        js .Lr_ebadf
        cmp r14, 2
        jbe .Lr_enotsock
        call rt_ent
        test rax, rax
        js .Lr_ret
        cmp edx, 2
        jne .Lr_enotsock
        cmp qword ptr [r15 + NSC + 24], 0
        jne 7f
        push r11
        mov esi, 1
        mov rdx, -1
        call rt_wait_fd
        pop r11
7:      cmp qword ptr [r15 + A4], 0
        je 4f
        mov rsi, [r15 + NSC + 16]
        mov rdx, [r15 + A7]
        cmp qword ptr [r15 + NSC + 24], 0
        je 2f
        # send: validate the destination, then pass it as (addr, addrlen)
        call rt_sockaddr_chk
        test rax, rax
        jnz .Lr_ret
        mov r8, [r15 + NSC + 16]
        mov r9, [r15 + A7]
        jmp 5f
2:      # recv: the buffer must hold the expected length; the kernel writes the length into NSC
        mov ecx, 16
        test r11d, 0x40
        jz 3f
        mov ecx, 28
3:      cmp rdx, rcx
        jb .Lr_einval
        mov r8, [r15 + NSC + 16]
        lea r9, [r15 + NSC]
        mov [r9], ecx
        jmp 5f
4:      xor r8d, r8d
        xor r9d, r9d
5:      mov rsi, [r15 + NSC + 32]
        mov rdx, [r15 + A2]
        xor r10d, r10d
        mov eax, 45
        cmp qword ptr [r15 + NSC + 24], 0
        je 6f
        mov r10d, 0x4000
        mov eax, 44
6:      syscall
        cmp rax, -4
        je 6b
        ret

# SysEpollCreate: A0 flags
        .globl rt_epoll_create
rt_epoll_create:
        mov r14, [r15 + A0]
        mov rax, -524289
        test r14, rax
        jnz .Lr_einval
        call rt_valloc
        test rax, rax
        js .Lr_ret
        mov rdi, r14
        or rdi, 0x80000
        mov eax, 291
        syscall
        test rax, rax
        js 1f
        call rt_relocate
        test rax, rax
        js .Lr_ret
        mov rcx, [r15 + VFD]
        lea rcx, [rcx + r8*8]
        mov [rcx], eax
        mov dword ptr [rcx + 4], 3
        mov rax, r8
        ret
1:      call rt_vfree
        ret

# SysEpollCtl: A0 epoll fd, A1 op (1 ADD, 2 DEL, 3 MOD), A2 fd, A3 events, A4 token
        .globl rt_epoll_ctl
rt_epoll_ctl:
        mov r14, [r15 + A0]
        test r14, r14
        js .Lr_ebadf
        cmp r14, 2
        jbe .Lr_einval
        call rt_ent
        test rax, rax
        js .Lr_ret
        cmp edx, 3
        jne .Lr_einval
        mov r9, rdi
        mov r12, r14
        mov r14, [r15 + A2]
        test r14, r14
        js .Lr_ebadf
        cmp r14, 2
        jbe .Lr_einval
        cmp r14, r12
        je .Lr_einval
        cmp r14, 1024
        jae .Lr_ebadf
        mov rcx, [r15 + VFD]
        lea rcx, [rcx + r14*8]
        mov eax, [rcx + 4]
        test eax, eax
        jle .Lr_ebadf
        and eax, 15
        cmp eax, 2
        je 1f
        cmp eax, 4
        jne .Lr_einval
1:      movsxd rdx, dword ptr [rcx]
        mov rsi, [r15 + A1]
        cmp rsi, 1
        jl .Lr_einval
        cmp rsi, 3
        jg .Lr_einval
        cmp rsi, 2
        je 2f
        mov rcx, [r15 + A3]
        mov rax, -30
        test rcx, rax
        jnz .Lr_einval
        lea r10, [r15 + NSC]
        mov [r10], ecx
        mov rax, [r15 + A4]
        mov [r10 + 4], rax
        jmp 3f
2:      xor r10d, r10d
3:      mov rdi, r9
        mov eax, 233
        syscall
        ret

# SysEpollWait: A0 epoll fd, A1 output offset (i64 units, 2 per event), A2 max events,
# A3 timeout ms, A4 output slot
        .globl rt_epoll_wait
rt_epoll_wait:
        mov r13, [r15 + A2]
        cmp r13, 1
        jl .Lr_einval
        cmp r13, 1024
        jg .Lr_einval
        mov r12, [r15 + A1]
        shl r13, 1
        mov rax, [r15 + A4]
        call rt_region
        lea rax, [rbx + r12*8]
        mov [r15 + NSC + 16], rax
        mov r14, [r15 + A0]
        test r14, r14
        js .Lr_ebadf
        cmp r14, 2
        jbe .Lr_einval
        call rt_ent
        test rax, rax
        js .Lr_ret
        cmp edx, 3
        jne .Lr_einval
        mov esi, 1
        mov rdx, [r15 + A3]
        call rt_wait_fd
        test rax, rax
        jz 9f
        mov rdx, [r15 + A2]
        cmp rdx, 64
        jle 1f
        mov edx, 64
1:      mov r10, [r15 + A3]
        cmp r10, -1
        jge 2f
        mov r10, -1
2:      cmp r10, 0x7fffffff
        jle 3f
        mov r10d, 0x7fffffff
3:      lea rsi, [r15 + EVB]
4:      mov eax, 232
        syscall
        cmp rax, -4
        je 4b
        test rax, rax
        jle 9f
        mov r8, rax
        mov rdi, [r15 + NSC + 16]
        lea rsi, [r15 + EVB]
        xor ecx, ecx
5:      cmp rcx, r8
        jae 6f
        mov eax, [rsi]
        mov [rdi], rax
        mov rax, [rsi + 4]
        mov [rdi + 8], rax
        add rsi, 12
        add rdi, 16
        inc rcx
        jmp 5b
6:      mov rax, r8
9:      ret

# ---------------------------------------------------------------- channels (single thread)
#
# A bounded channel is a header and a ring of `cap` slots in the channel block of the program
# (r15 + CHB holds its base): [hdr] head index, [hdr+8] count, [hdr+16] closed flag, [hdr+24] the os
# fd + 1 of a bound eventfd (ChanBindEventfd; 0 none), [hdr+32] the bytes of this channel's block, [hdr+40]
# the slots. A scalar slot is 8 bytes; a region slot is a length word and `max` bytes, `stride`
# bytes in all. Tasks are coroutines on one thread (see the tasks section below): a blocking send to a
# full channel or a blocking receive from an empty open one waits (rt_block) and retries, so the
# other tasks run. A non-blocking operation that fails (EAGAIN) yields too, so a polling loop lets the
# others run. With no other task that can make progress the process exits with status 75.
#
# Arguments: A0 header address, A1 value (scalar) or source address (region), A2 cap (scalar) or
# length in bytes (region send) or destination capacity (region receive), A3 cap, A4 max bytes,
# A5 mode (1: non-blocking), A6 slot stride. Results in rax: 0 ok / closed; 1 got; -11 EAGAIN;
# -32 EPIPE. The received value goes to CLV, the received length to CLL; both are 0 unless the
# receive got an item (Rust: last_chan_val and the destination length are 0 on EAGAIN and on closed).
# A region send (rt_chan_send_r) gets the offset (from r15) of the source region's length cell in
# A7 and sets that cell to 0 when the send succeeds (the region is moved).

        .set CHB, 2400
        .set CLV, 2408
        .set CLL, 2416

        .set TASKS, 2424
        .set CHT, 2432
        .set TSTK, 8388608
        .set TBLK, 20480

        .macro PROGRESS
        mov rax, [r15 + TASKS]
        test rax, rax
        jz 9f
        mov qword ptr [rax + 8], 0
9:
        .endm

rt_chan_send:
        mov rbx, [r15 + A0]
        cmp qword ptr [rbx + 16], 0
        jne .Lc_epipe
        mov rcx, [r15 + A3]
        mov rax, [rbx + 8]
        cmp rax, rcx
        jb 1f
        cmp qword ptr [r15 + A5], 0
        jne .Lc_eagain
        jmp .Lr_send
1:      mov rdx, [rbx]
        add rdx, rax
        cmp rdx, rcx
        jb 2f
        sub rdx, rcx
2:      mov rsi, [r15 + A1]
        mov [rbx + rdx*8 + 40], rsi
        inc qword ptr [rbx + 8]
        call rt_chan_wake
        PROGRESS
        xor eax, eax
        ret

rt_chan_recv:
        mov qword ptr [r15 + CLV], 0
        mov rbx, [r15 + A0]
        cmp qword ptr [rbx + 8], 0
        jne 1f
        cmp qword ptr [rbx + 16], 0
        jne .Lc_closed
        cmp qword ptr [r15 + A5], 0
        jne .Lc_eagain
        jmp .Lr_recv
1:      mov rcx, [r15 + A3]
        mov rdx, [rbx]
        mov rsi, [rbx + rdx*8 + 40]
        mov [r15 + CLV], rsi
        inc rdx
        cmp rdx, rcx
        jb 2f
        xor edx, edx
2:      mov [rbx], rdx
        dec qword ptr [rbx + 8]
        PROGRESS
        mov eax, 1
        ret

rt_chan_send_r:
        mov rbx, [r15 + A0]
        cmp qword ptr [rbx + 16], 0
        jne .Lc_epipe
        mov rcx, [r15 + A3]
        mov rax, [rbx + 8]
        cmp rax, rcx
        jb 1f
        cmp qword ptr [r15 + A5], 0
        jne .Lc_eagain
        jmp .Lr_send_r
1:      mov rdx, [rbx]
        add rdx, rax
        cmp rdx, rcx
        jb 2f
        sub rdx, rcx
2:      imul rdx, qword ptr [r15 + A6]
        lea rdi, [rbx + rdx + 40]
        mov rcx, [r15 + A2]
        cmp rcx, [r15 + A4]
        jbe 3f
        mov rcx, [r15 + A4]
3:      mov [rdi], rcx
        add rdi, 8
        mov rsi, [r15 + A1]
        rep movsb
        inc qword ptr [rbx + 8]
        # the source region is moved: its length (the cell at offset A7 from r15) becomes 0
        mov rcx, [r15 + A7]
        mov qword ptr [r15 + rcx], 0
        call rt_chan_wake
        PROGRESS
        xor eax, eax
        ret

rt_chan_recv_r:
        mov qword ptr [r15 + CLL], 0
        mov rbx, [r15 + A0]
        cmp qword ptr [rbx + 8], 0
        jne 1f
        cmp qword ptr [rbx + 16], 0
        jne .Lc_closed
        cmp qword ptr [r15 + A5], 0
        jne .Lc_eagain
        jmp .Lr_recv_r
1:      mov rsi, [rbx]
        imul rsi, qword ptr [r15 + A6]
        lea rsi, [rbx + rsi + 40]
        mov rcx, [rsi]
        mov [r15 + CLL], rcx
        add rsi, 8
        mov rdx, [r15 + A2]
        cmp rcx, rdx
        jbe 2f
        mov rcx, rdx
2:      mov rdi, [r15 + A1]
        rep movsb
        mov rcx, [r15 + A3]
        mov rdx, [rbx]
        inc rdx
        cmp rdx, rcx
        jb 3f
        xor edx, edx
3:      mov [rbx], rdx
        dec qword ptr [rbx + 8]
        PROGRESS
        mov eax, 1
        ret

rt_chan_close:
        mov rbx, [r15 + A0]
        mov qword ptr [rbx + 16], 1
        call rt_chan_wake
        PROGRESS
        xor eax, eax
        ret

.Lc_closed:
        xor eax, eax
        ret
.Lc_eagain:
        call rt_yield
        mov rax, -11
        ret
.Lc_epipe:
        mov rax, -32
        ret
.Lr_send:
        call rt_block
        jmp rt_chan_send
.Lr_send_r:
        call rt_block
        jmp rt_chan_send_r
.Lr_recv:
        call rt_block
        jmp rt_chan_recv
.Lr_recv_r:
        call rt_block
        jmp rt_chan_recv_r

# ---------------------------------------------------------------- tasks (cooperative)
#
# A task is a coroutine on the one OS thread. Its native stack (TSTK bytes) and its runtime block (a copy of
# the spawner's block, TBLK bytes, with fresh buffers for every declared region and depth and stack budget at
# zero) are mapped at spawn. The blocks share the task table (r15 + TASKS): a header (+0 cur: the running
# slot, +8 idle: waits since the last progress) and 65 slots of 64 bytes at 64 + 64*i: +0 state (0 free,
# 1 running, 2 done), +8 gen (starts at 1; handle = gen << 16 | slot), +16 saved rsp, +24 result. Slot 0 is
# the main task. TaskSpawn runs the worker at once (eager) until it finishes or waits. A channel operation
# that would wait, and a TaskJoin of a running task, call rt_block: that switches to the next running task
# (round robin) and retries. Progress (a channel operation, a spawn, a task end, a join) clears idle. When
# every task waits and 4M waits pass without progress, the process exits with 75 (Rust threads would hang).

# rt_mmap: rsi = bytes -> rax = address (negative errno on failure)
rt_mmap:
        xor edi, edi
        mov edx, 3
        mov r10d, 0x22
        mov r8, -1
        xor r9d, r9d
        mov eax, 9
        syscall
        ret

.Loom:
        mov edi, 74
        mov eax, 231
        syscall

# rt_task_spawn: A0 = entry address of the worker, A1..A4 = its arguments (copied into the child block).
# rax = handle (gen << 16 | slot), or -11 (EAGAIN) when all 64 slots are in use. The worker runs first.
rt_task_spawn:
        mov rbx, [r15 + TASKS]
        test rbx, rbx
        jnz 2f
        mov esi, 8192
        call rt_mmap
        test rax, rax
        js .Loom
        mov [r15 + TASKS], rax
        mov rbx, rax
        xor ecx, ecx
3:      mov rdx, rcx
        shl rdx, 6
        lea rdx, [rbx + rdx + 64]
        mov qword ptr [rdx], 0
        mov qword ptr [rdx + 8], 1
        inc rcx
        cmp rcx, 65
        jb 3b
        mov qword ptr [rbx + 64], 1
2:      mov ecx, 1
4:      mov rdx, rcx
        shl rdx, 6
        lea rdx, [rbx + rdx + 64]
        cmp qword ptr [rdx], 0
        je 5f
        inc rcx
        cmp rcx, 65
        jb 4b
        mov rax, -11
        ret
5:      mov r12, rcx
        mov esi, TBLK
        call rt_mmap
        test rax, rax
        js .Loom
        mov r14, rax
        mov rdi, rax
        mov rsi, r15
        mov ecx, TBLK
        rep movsb
        mov qword ptr [r14], 0
        mov qword ptr [r14 + 40], 0
        xor ebx, ebx
6:      mov r13, rbx
        shl r13, 5
        cmp qword ptr [r15 + r13 + 80], 0
        je 7f
        mov rsi, [r15 + r13 + 80]
        imul rsi, qword ptr [r15 + r13 + 88]
        test rsi, rsi
        jnz 8f
        mov esi, 4096
8:      add rsi, 4095
        and rsi, -4096
        call rt_mmap
        test rax, rax
        js .Loom
        mov [r14 + r13 + 64], rax
        mov qword ptr [r14 + r13 + 72], 0
7:      inc rbx
        cmp rbx, 64
        jb 6b
        mov esi, TSTK
        call rt_mmap
        test rax, rax
        js .Loom
        lea rdx, [rax + TSTK - 64]
        mov [rdx], r14
        mov qword ptr [rdx + 8], 0
        mov qword ptr [rdx + 16], 0
        mov qword ptr [rdx + 24], 0
        mov qword ptr [rdx + 32], 0
        mov qword ptr [rdx + 40], 0
        lea rsi, [rip + rt_task_start]
        mov [rdx + 48], rsi
        mov qword ptr [rdx + 56], 0
        mov rax, [r15 + TASKS]
        mov rsi, r12
        shl rsi, 6
        lea rsi, [rax + rsi + 64]
        mov qword ptr [rsi], 1
        mov [rsi + 16], rdx
        mov qword ptr [rsi + 24], 0
        mov rax, [rsi + 8]
        shl rax, 16
        or rax, r12
        push rax
        PROGRESS
        mov rsi, r12
        call rt_switch_to
        pop rax
        ret

# rt_task_join: A0 = handle -> rax = the worker's result; -22 (EINVAL) for slot 0, a slot above 64 or gen 0,
# -3 (ESRCH) when the handle is not live, -35 (EDEADLK) when the task joins itself. Waits (rt_block) while the worker runs; the slot is freed and
# its gen advanced.
rt_task_join:
        mov rbx, [r15 + A0]
        mov rcx, rbx
        and rcx, 65535
        mov r12, rbx
        shr r12, 16
        cmp rcx, 1
        jb 9f
        cmp rcx, 64
        ja 9f
        test r12d, r12d
        jz 9f
        mov r13, [r15 + TASKS]
        test r13, r13
        jz 8f
        mov rdx, rcx
        shl rdx, 6
        lea r14, [r13 + rdx + 64]
        cmp qword ptr [r14], 0
        je 8f
        cmp qword ptr [r14 + 8], r12
        jne 8f
        cmp rcx, qword ptr [r13]
        je 7f
1:      cmp qword ptr [r14], 2
        je 2f
        cmp qword ptr [r14], 0
        je 8f
        cmp qword ptr [r14 + 8], r12
        jne 8f
        call rt_block
        jmp 1b
2:      mov rax, [r14 + 24]
        mov qword ptr [r14], 0
        inc qword ptr [r14 + 8]
        mov qword ptr [r13 + 8], 0
        ret
7:      mov rax, -35
        ret
8:      mov rax, -3
        ret
9:      mov rax, -22
        ret

# rt_block: the running task has to wait for another task. Counts the wait (idle), then lets the next
# running task run. Returns when this task is resumed; the caller retries.
rt_block:
        mov rax, [r15 + TASKS]
        test rax, rax
        jz .Ldead
        inc qword ptr [rax + 8]
        cmp qword ptr [rax + 8], 4194304
        ja .Ldead
        jmp rt_yield
.Ldead:
        mov edi, 75
        mov eax, 231
        syscall

# rt_yield: switch to the next running task after the current one (round robin). Returns at once when no
# other task is running.
rt_yield:
        mov rax, [r15 + TASKS]
        test rax, rax
        jz 9f
        mov rcx, [rax]
        mov rdx, rcx
1:      inc rdx
        cmp rdx, 65
        jb 2f
        xor edx, edx
2:      cmp rdx, rcx
        je 9f
        mov rsi, rdx
        shl rsi, 6
        cmp qword ptr [rax + rsi + 64], 1
        jne 1b
        mov rsi, rdx
        jmp rt_switch_to
9:      ret

# rt_switch_to: rsi = target slot. Saves the callee-saved registers and rsp of the running task in its slot,
# then resumes the target (its saved frame: r15 r14 r13 r12 rbx rbp, return address).
rt_switch_to:
        push rbp
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov rax, [r15 + TASKS]
        mov rdx, [rax]
        mov rcx, rdx
        shl rcx, 6
        lea rcx, [rax + rcx + 64]
        mov [rcx + 16], rsp
        mov [rax], rsi
        mov rcx, rsi
        shl rcx, 6
        lea rcx, [rax + rcx + 64]
        mov rsp, [rcx + 16]
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        pop rbp
        ret

# rt_task_start: first run of a task (its initial frame returns here with r15 = its block). rax = table.
rt_task_start:
        mov rdi, [r15 + A1]
        mov rsi, [r15 + A2]
        mov rdx, [r15 + A3]
        mov rcx, [r15 + A4]
        call qword ptr [r15 + A0]
        mov rbx, rax
        mov rax, [r15 + TASKS]
        mov rdx, [rax]
        mov rsi, rdx
        shl rsi, 6
        lea rsi, [rax + rsi + 64]
        mov [rsi + 24], rbx
        mov qword ptr [rsi], 2
        mov qword ptr [rax + 8], 0
        jmp rt_leave

# rt_leave: the running task is done. Resumes the next running task (the main task is always one); nothing
# is saved. rax = table.
rt_leave:
        mov rdx, [rax]
1:      inc rdx
        cmp rdx, 65
        jb 2f
        xor edx, edx
2:      mov rsi, rdx
        shl rsi, 6
        cmp qword ptr [rax + rsi + 64], 1
        jne 1b
        mov [rax], rdx
        mov rsi, rdx
        shl rsi, 6
        lea rsi, [rax + rsi + 64]
        mov rsp, [rsi + 16]
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        pop rbp
        ret

# SysEventfd: A0 initval (0 .. u32 max), A1 flags (only EFD_NONBLOCK 0x800, EFD_CLOEXEC 0x80000) -> guest fd
# of kind 4 (eventfd) that can read and write; -22 for a bad initval or flag, -24 with no guest fd free
        .globl rt_eventfd
rt_eventfd:
        mov r12, [r15 + A0]
        mov rax, 0xFFFFFFFF00000000
        test r12, rax
        jnz .Lr_einval
        mov r14, [r15 + A1]
        mov rax, -526337
        test r14, rax
        jnz .Lr_einval
        call rt_valloc
        test rax, rax
        js .Lr_ret
        mov rdi, r12
        mov rsi, r14
        or rsi, 0x80000
        mov eax, 290
        syscall
        test rax, rax
        js 1f
        call rt_relocate
        test rax, rax
        js .Lr_ret
        mov rcx, [r15 + VFD]
        lea rcx, [rcx + r8*8]
        mov [rcx], eax
        mov dword ptr [rcx + 4], 0x34
        mov rax, r8
        ret
1:      call rt_vfree
        ret

# rt_wait_fd: rdi = os fd, esi = poll events, rdx = timeout in ms (negative: none). Tasks are coroutines on
# one thread, so a blocking read, accept, recvfrom or epoll_wait would stop every other task (Rust runs
# them on threads). While another task is running this polls the fd with a zero timeout and yields
# between polls (a wait for outside input counts as progress). rax = 1 when the fd is ready or no other
# task runs (the call may then block), 0 when the timeout passed first. rdi is kept.
rt_wait_fd:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        sub rsp, 32
        mov r12, rdi
        mov r13, rsi
        mov r14, rdx
        mov rbp, -1
1:      mov rax, [r15 + TASKS]
        test rax, rax
        jz 8f
        mov rcx, [rax]
        xor edx, edx
2:      cmp rdx, rcx
        je 3f
        mov rsi, rdx
        shl rsi, 6
        cmp qword ptr [rax + rsi + 64], 1
        je 4f
3:      inc rdx
        cmp rdx, 65
        jb 2b
        jmp 8f
4:      mov [rsp], r12d
        mov [rsp + 4], r13w
        mov word ptr [rsp + 6], 0
        mov rdi, rsp
        mov esi, 1
        xor edx, edx
        mov eax, 7
        syscall
        test rax, rax
        jnz 8f
        test r14, r14
        jz 7f
        js 6f
        mov edi, 1
        lea rsi, [rsp + 16]
        mov eax, 228
        syscall
        imul rcx, qword ptr [rsp + 16], 1000
        mov rax, [rsp + 24]
        xor edx, edx
        mov ebx, 1000000
        div rbx
        add rax, rcx
        cmp rbp, -1
        jne 5f
        lea rbp, [rax + r14]
5:      cmp rax, rbp
        jge 7f
6:      PROGRESS
        call rt_yield
        jmp 1b
7:      xor eax, eax
        jmp 9f
8:      mov eax, 1
9:      mov rdi, r12
        add rsp, 32
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

# rt_chan_wake: rbx = channel header. When an eventfd is bound to the channel ([rbx+24] = os fd + 1),
# write the 8-byte value 1 to it (a send or a close: Rust's emit_chan_wakeup_eventfd_r13d)
rt_chan_wake:
        mov rdi, [rbx + 24]
        test rdi, rdi
        jz 1f
        dec rdi
        push 1
        mov rsi, rsp
        mov edx, 8
        mov eax, 1
        syscall
        pop rax
1:      ret

# rt_chan_unbind: rdi = os fd of an eventfd being closed: every channel bound to it is unbound
# (r15 + CHT holds the bytes of the channel block). rdi is kept.
rt_chan_unbind:
        mov rsi, [r15 + CHB]
        test rsi, rsi
        jz 3f
        mov r8, [r15 + CHT]
        xor ecx, ecx
        lea r9, [rdi + 1]
1:      cmp rcx, r8
        jae 3f
        lea rdx, [rsi + rcx]
        cmp [rdx + 24], r9
        jne 2f
        mov qword ptr [rdx + 24], 0
2:      mov rax, [rdx + 32]
        test rax, rax
        jz 3f
        add rcx, rax
        jmp 1b
3:      ret

# ChanBindEventfd: A0 guest eventfd (-1: unbind), A1 channel header -> 0, -9 (EBADF: negative, not
# open), -22 (EINVAL: 0..2, not an eventfd)
        .globl rt_chan_bind
rt_chan_bind:
        mov rbx, [r15 + A1]
        mov r14, [r15 + A0]
        cmp r14, -1
        jne 1f
        mov qword ptr [rbx + 24], 0
        xor eax, eax
        ret
1:      test r14, r14
        js .Lr_ebadf
        cmp r14, 2
        jbe .Lr_einval
        call rt_ent
        test rax, rax
        js .Lr_ret
        cmp edx, 4
        jne .Lr_einval
        lea rax, [rdi + 1]
        mov [rbx + 24], rax
        xor eax, eax
        ret

# SysCpuCount: the CPUs of the process's affinity mask (sched_getaffinity, 128 bytes), at least 1
        .globl rt_cpu_count
rt_cpu_count:
        sub rsp, 128
        xor eax, eax
        mov ecx, 16
        mov rdi, rsp
1:      mov [rdi], rax
        add rdi, 8
        dec ecx
        jnz 1b
        xor edi, edi
        mov esi, 128
        mov rdx, rsp
        mov eax, 204
        syscall
        test rax, rax
        jle 5f
        xor edx, edx
        mov ecx, 16
        mov rsi, rsp
2:      mov r8, [rsi]
3:      test r8, r8
        jz 4f
        lea r9, [r8 - 1]
        and r8, r9
        inc rdx
        jmp 3b
4:      add rsi, 8
        dec ecx
        jnz 2b
        mov eax, 1
        test rdx, rdx
        cmovg rax, rdx
        add rsp, 128
        ret
5:      mov eax, 1
        add rsp, 128
        ret
