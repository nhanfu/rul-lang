# rux/rt/sys.S: Linux syscall runtime routines that rux/x64.rul copies into every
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
# After editing this file run rux/rt/blob.py: it writes the byte string and the entry offsets into the backend.

        .intel_syntax noprefix
        .text
        .set CAP, 48
        .set ARGV, 16
        .set ARGC, 24
        .set VFD, 56
        .set A0, 2304
        .set A1, 2312
        .set A2, 2320
        .set A3, 2328
        .set A4, 2336
        .set A5, 2344
        .set A6, 2352
        .set STB, 2112
        .set PATH, 4096

# Bindings of channels to eventfds: one table for the whole program, in the block of the thread that spawned first
# (the main thread). Each block holds its address in BINDP (0: the program has not spawned, the table is its own).
# BINDN, relative to the table, is one past the highest entry ever used: 0 means that no channel was ever bound.
        .set BIND, 3328
        .set BINDP, 3624
        .set BINDN, 304
        .set VDSO, 3640

.macro bind_table reg
        mov \reg, [r15 + BINDP]
        test \reg, \reg
        jnz 90f
        lea \reg, [r15 + BIND]
90:
.endm

rt_base:

# desc: rax = slot -> r9 = &region descriptor, rbx = base, r8 = len
rt_desc:
        shl rax, 5
        lea r9, [r15 + rax + 64]
        mov rbx, [r9]
        mov r8, [r9 + 8]
        ret

# slice: r12 = offset, r13 = length, r8 = region length; trap 71 unless it fits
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

# rt_die: edi = 71, 74 or 75: the line of that trap on stderr (the texts of K_TRAP71, K_TRAP74 and K_TRAP75 in
# rux/x6/base.rux), then the whole process ends with the code
rt_die:
        lea rsi, [rip + .Ltrap71]
        mov edx, .Ltrap74 - .Ltrap71
        cmp edi, 71
        je 2f
        lea rsi, [rip + .Ltrap74]
        mov edx, .Ltrap75 - .Ltrap74
        cmp edi, 74
        je 2f
        lea rsi, [rip + .Ltrap75]
        mov edx, .Ltrap_end - .Ltrap75
2:      mov r12d, edi
        mov edi, 2
        mov eax, 1
        syscall
        mov edi, r12d
        mov eax, 231
        syscall
.Ltrap71:
        .ascii "trap 71: index out of range\n"
.Ltrap74:
        .ascii "trap 74: a region would pass its max, or the system refused memory\n"
.Ltrap75:
        .ascii "trap 75: the program is blocked: no thread can go on\n"
.Ltrap_end:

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
        bind_table r9
        cmp qword ptr [r9 + BINDN], 0
        je 6f
        call rt_lock
        xor r10d, r10d
5:      cmp r10, [r9 + BINDN]
        jae 8f
        mov r11, r10
        shl r11, 4
        cmp qword ptr [r9 + r11 + 8], rdi
        jne 7f
        cmp qword ptr [r9 + r11], 0
        je 7f
        mov qword ptr [r9 + r11], 0
        mov qword ptr [r9 + r11 + 8], 0
7:      inc r10
        jmp 5b
8:      call rt_unlock
6:      lea rcx, [rcx + rdi*8]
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
        mov rax, [r15 + VDSO]
        test rax, rax
        jnz 1f
        call rt_vdso_find
        mov [r15 + VDSO], rax
        mov rdi, [r15 + A0]
1:      lea rsi, [r15 + STB]
        cmp rax, 1
        je 2f
        mov rbx, rsp
        and rsp, -16
        call rax
        mov rsp, rbx
        movsxd rax, eax
        jmp 3f
2:      mov eax, 228
        syscall
3:      test rax, rax
        js .Lr_ret
        mov rax, [r15 + STB]
        imul rax, rax, 1000000000
        add rax, [r15 + STB + 8]
        ret

# rt_vdso_find: rax = the address of __vdso_clock_gettime, or 1 when there is none (no program arguments, as in a
# --shared library, no vDSO, or no such symbol). The auxiliary vector follows the environment pointers on the start
# stack; AT_SYSINFO_EHDR (33) is the ELF header of the vDSO. Clobbers rbx, rcx, rdx, rsi, rdi, r8 to r13.
rt_vdso_find:
        mov rsi, [r15 + ARGV]
        test rsi, rsi
        jz .Lv_none
        mov rcx, [r15 + ARGC]
        lea rsi, [rsi + rcx*8 + 8]
1:      cmp qword ptr [rsi], 0
        lea rsi, [rsi + 8]
        jne 1b
2:      mov rax, [rsi]
        test rax, rax
        jz .Lv_none
        mov rbx, [rsi + 8]
        add rsi, 16
        cmp rax, 33
        jne 2b
        test rbx, rbx
        jz .Lv_none
        # program headers: r8 = load bias (of PT_LOAD), r9 = the dynamic section (PT_DYNAMIC, a file offset)
        mov rsi, [rbx + 32]
        add rsi, rbx
        movzx ecx, word ptr [rbx + 56]
        mov r8, -1
        xor r9d, r9d
3:      test ecx, ecx
        jz 6f
        cmp dword ptr [rsi], 1
        jne 4f
        mov r8, rbx
        add r8, [rsi + 8]
        sub r8, [rsi + 16]
4:      cmp dword ptr [rsi], 2
        jne 5f
        mov r9, [rsi + 8]
        add r9, rbx
5:      add rsi, 56
        dec ecx
        jmp 3b
6:      cmp r8, -1
        je .Lv_none
        test r9, r9
        jz .Lv_none
        # dynamic entries: r10 = DT_STRTAB (5), r11 = DT_SYMTAB (6), r12 = DT_HASH (4)
        xor r10d, r10d
        xor r11d, r11d
        xor r12d, r12d
7:      mov rax, [r9]
        mov rdx, [r9 + 8]
        add r9, 16
        test rax, rax
        jz 11f
        add rdx, r8
        cmp rax, 5
        jne 8f
        mov r10, rdx
8:      cmp rax, 6
        jne 9f
        mov r11, rdx
9:      cmp rax, 4
        jne 7b
        mov r12, rdx
        jmp 7b
11:     test r10, r10
        jz .Lv_none
        test r11, r11
        jz .Lv_none
        test r12, r12
        jz .Lv_none
        # every symbol: a defined function with the wanted name
        mov r13d, [r12 + 4]
12:     test r13d, r13d
        jz .Lv_none
        mov al, [r11 + 4]
        and al, 15
        cmp al, 2
        jne 13f
        cmp word ptr [r11 + 6], 0
        je 13f
        mov esi, [r11]
        add rsi, r10
        lea rdi, [rip + .Lv_name]
        mov ecx, .Lv_name_end - .Lv_name
        repe cmpsb
        jne 13f
        mov rax, r8
        add rax, [r11 + 8]
        ret
13:     add r11, 24
        dec r13d
        jmp 12b
.Lv_none:
        mov eax, 1
        ret
.Lv_name:
        .ascii "__vdso_clock_gettime\0"
.Lv_name_end:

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
        cmp qword ptr [r15 + A4], 0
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

# ---------------------------------------------------------------- channels and tasks (OS threads)
#
# A bounded channel is a header and a ring of `cap` slots in the channel block of the program
# (r15 + CHB holds its base, the same in every task): [hdr] head index, [hdr+8] count, [hdr+16] closed flag,
# [hdr+24] the slots. A scalar slot is 8 bytes; a region slot is a length word and `max` bytes, `stride` bytes
# in all. Tasks are OS threads (see the tasks section below), so every channel operation runs under the task
# table lock (rt_lock) when the program has tasks. A blocking send to a full channel or a blocking receive from
# an empty open one waits (rt_wait: a futex sleep on the progress word of the task table) and then retries from
# the start. Every operation that changes a channel is progress: it wakes the sleepers (rt_progress). A
# non-blocking operation that fails (EAGAIN) gives the processor to the other threads (sched_yield), so a
# polling loop lets them run. When every live thread waits, the process exits with status 75; without tasks a
# blocking operation that cannot proceed exits with 75 at once.
#
# Arguments: A0 header address, A1 value (scalar) or source address (region), A2 cap (scalar) or length in bytes
# (region send) or destination capacity (region receive), A3 cap, A4 max bytes, A5 mode (1: non-blocking), A6 slot
# stride. Results in rax: 0 ok / closed; 1 got; -11 EAGAIN; -32 EPIPE. The received value goes to CLV, the received
# length to CLL; both are 0 unless the receive got an item (Rust: last_chan_val and the destination length are 0 on
# EAGAIN and on closed). A region send (rt_chan_send_r) gets the offset (from r15) of the source region's length cell
# in A7 and sets that cell to 0 when the send succeeds (the region is moved).

        .set CHB, 2400
        .set CLV, 2408
        .set CLL, 2416
        .set CLGOT, 2368

        .set TASKS, 2424
        .set TSEQ, 2432
        .set TSLOT, 2440
        .set OWN, 2448
        .set TSTK, 8388608
        .set TBLK, 20480

# rt_lock: takes the task table lock (a futex mutex; the word at TASKS+0 is 0 free, 1 held, 2 held with sleepers).
# Does nothing when the program has no tasks: then only the main thread exists. Preserves every register but the
# flags.
rt_lock:
        cmp qword ptr [r15 + TASKS], 0
        je 9f
        push rax
        push rcx
        push rdx
        push rdi
        push rsi
        push r10
        push r11
        mov rcx, [r15 + TASKS]
        xor eax, eax
        mov edx, 1
        lock cmpxchg dword ptr [rcx], edx
        jz 8f
1:      mov eax, 2
        xchg dword ptr [rcx], eax
        test eax, eax
        jz 8f
        mov rdi, rcx
        xor esi, esi
        mov edx, 2
        xor r10d, r10d
        mov eax, 202
        syscall
        mov rcx, [r15 + TASKS]
        jmp 1b
8:      pop r11
        pop r10
        pop rsi
        pop rdi
        pop rdx
        pop rcx
        pop rax
9:      ret

# rt_unlock: releases the task table lock and wakes one sleeper of the lock when there is one. Preserves every
# register but the flags.
rt_unlock:
        cmp qword ptr [r15 + TASKS], 0
        je 9f
        push rax
        push rcx
        push rdx
        push rdi
        push rsi
        push r10
        push r11
        mov rcx, [r15 + TASKS]
        xor eax, eax
        xchg dword ptr [rcx], eax
        cmp eax, 2
        jne 8f
        mov rdi, rcx
        mov esi, 1
        mov edx, 1
        mov eax, 202
        syscall
8:      pop r11
        pop r10
        pop rsi
        pop rdi
        pop rdx
        pop rcx
        pop rax
9:      ret

# rt_progress (lock held): the state of a channel or a task changed. Advances the progress word and, when threads
# sleep in rt_wait, wakes them all and clears nwait (they count themselves again when they sleep once more).
# Preserves every register but the flags.
rt_progress:
        cmp qword ptr [r15 + TASKS], 0
        je 9f
        push rax
        push rcx
        push rdx
        push rdi
        push rsi
        push r10
        push r11
        mov rcx, [r15 + TASKS]
        inc dword ptr [rcx + 8]
        cmp qword ptr [rcx + 16], 0
        je 8f
        mov qword ptr [rcx + 16], 0
        lea rdi, [rcx + 8]
        mov esi, 1
        mov edx, 0x7fffffff
        mov eax, 202
        syscall
8:      pop r11
        pop r10
        pop rsi
        pop rdi
        pop rdx
        pop rcx
        pop rax
9:      ret

# rt_wait (lock held): the running operation has to wait for another thread. Deadlock: when every live thread already
# waits (nwait + 1 == live: the count includes this thread), no thread can make progress, so the process exits with
# 75. Otherwise this thread counts itself in nwait, records the progress word, releases the lock and sleeps until the
# progress word changes (FUTEX_WAIT returns at once when it has already changed). FUTEX_WAIT may also return with the
# word unchanged; the thread then sleeps again. It must not go back to its caller: it is still in nwait, only
# rt_progress clears the count, and a second count of one thread would look like a deadlock. Returns with the lock
# released; the caller retries.
rt_wait:
        mov rcx, [r15 + TASKS]
        test rcx, rcx
        jz .Ldead
        mov eax, [rcx + 8]
        mov [r15 + TSEQ], rax
        mov rsi, [rcx + 16]
        inc rsi
        cmp rsi, [rcx + 24]
        jae .Ldead
        mov [rcx + 16], rsi
        call rt_unlock
1:      mov rdi, [r15 + TASKS]
        add rdi, 8
        xor esi, esi
        mov rdx, [r15 + TSEQ]
        xor r10d, r10d
        mov eax, 202
        syscall
        mov rcx, [r15 + TASKS]
        mov eax, [rcx + 8]
        cmp eax, [r15 + TSEQ]
        je 1b
        ret
.Ldead:
        mov edi, 75
        jmp rt_die

# rt_os_yield: lets another thread run (sched_yield). Only when the program has tasks.
rt_os_yield:
        cmp qword ptr [r15 + TASKS], 0
        je 9f
        mov eax, 24
        syscall
9:      ret

# The channel operations. Each one takes the lock, runs its body (.L*_try: it returns 0 or 1 when it did the
# operation, -32 when the channel is closed for a send, -11 when it would wait, and changes nothing in that case),
# and on -11 either gives up (non-blocking: sched_yield, -11) or waits (rt_wait) and starts again.

rt_chan_send:
1:      call rt_lock
        call .Lsend_try
        cmp rax, -11
        jne 2f
        cmp qword ptr [r15 + A5], 0
        jne 3f
        call rt_wait
        jmp 1b
2:      cmp rax, 1
        ja 4f
        call rt_progress
4:      call rt_unlock
        ret
3:      call rt_unlock
        call rt_os_yield
        mov rax, -11
        ret

rt_chan_recv:
1:      call rt_lock
        call .Lrecv_try
        cmp rax, -11
        jne 2f
        cmp qword ptr [r15 + A5], 0
        jne 3f
        call rt_wait
        jmp 1b
2:      cmp rax, 1
        ja 4f
        call rt_progress
4:      call rt_unlock
        ret
3:      call rt_unlock
        call rt_os_yield
        mov rax, -11
        ret

rt_chan_send_r:
1:      call rt_lock
        call .Lsend_r_try
        cmp rax, -11
        jne 2f
        cmp qword ptr [r15 + A5], 0
        jne 3f
        call rt_wait
        jmp 1b
2:      cmp rax, 1
        ja 4f
        call rt_progress
4:      call rt_unlock
        ret
3:      call rt_unlock
        call rt_os_yield
        mov rax, -11
        ret

rt_chan_recv_r:
1:      call rt_lock
        call .Lrecv_r_try
        cmp rax, -11
        jne 2f
        cmp qword ptr [r15 + A5], 0
        jne 3f
        call rt_wait
        jmp 1b
2:      cmp rax, 1
        ja 4f
        call rt_progress
4:      call rt_unlock
        ret
3:      call rt_unlock
        call rt_os_yield
        mov rax, -11
        ret

rt_chan_noval:
        mov edi, 2
        lea rsi, [rip + .Lnoval_text]
        mov edx, .Lnoval_end - .Lnoval_text
        mov eax, 1
        syscall
        ret
.Lnoval_text:
        .ascii "rux: recv_val: no value was received (the channel was empty or closed)\n"
.Lnoval_end:

rt_chan_close:
        call rt_lock
        mov rbx, [r15 + A0]
        mov qword ptr [rbx + 16], 1
        call rt_wake
        call rt_progress
        call rt_unlock
        xor eax, eax
        ret

# .Lsend_try (lock held): a scalar send.
.Lsend_try:
        mov rbx, [r15 + A0]
        cmp qword ptr [rbx + 16], 0
        jne .Lc_epipe
        mov rcx, [r15 + A3]
        mov rax, [rbx + 8]
        cmp rax, rcx
        jb 1f
        jmp .Lc_full
1:      mov rdx, [rbx]
        add rdx, rax
        cmp rdx, rcx
        jb 2f
        sub rdx, rcx
2:      mov rsi, [r15 + A1]
        mov [rbx + rdx*8 + 24], rsi
        inc qword ptr [rbx + 8]
        call rt_wake
        xor eax, eax
        ret

# .Lrecv_try (lock held): a scalar receive.
.Lrecv_try:
        mov qword ptr [r15 + CLV], 0
        mov qword ptr [r15 + CLGOT], 0
        mov rbx, [r15 + A0]
        cmp qword ptr [rbx + 8], 0
        jne 1f
        cmp qword ptr [rbx + 16], 0
        jne .Lc_closed
        jmp .Lc_full
1:      mov rcx, [r15 + A3]
        mov rdx, [rbx]
        mov rsi, [rbx + rdx*8 + 24]
        mov [r15 + CLV], rsi
        mov qword ptr [r15 + CLGOT], 1
        inc rdx
        cmp rdx, rcx
        jb 2f
        xor edx, edx
2:      mov [rbx], rdx
        dec qword ptr [rbx + 8]
        mov eax, 1
        ret

# .Lsend_r_try (lock held): a region send.
.Lsend_r_try:
        mov rbx, [r15 + A0]
        cmp qword ptr [rbx + 16], 0
        jne .Lc_epipe
        mov rcx, [r15 + A3]
        mov rax, [rbx + 8]
        cmp rax, rcx
        jb 1f
        jmp .Lc_full
1:      mov rdx, [rbx]
        add rdx, rax
        cmp rdx, rcx
        jb 2f
        sub rdx, rcx
2:      imul rdx, qword ptr [r15 + A6]
        lea rdi, [rbx + rdx + 24]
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
        call rt_wake
        xor eax, eax
        ret

# .Lrecv_r_try (lock held): a region receive.
.Lrecv_r_try:
        mov qword ptr [r15 + CLL], 0
        mov rbx, [r15 + A0]
        cmp qword ptr [rbx + 8], 0
        jne 1f
        cmp qword ptr [rbx + 16], 0
        jne .Lc_closed
        jmp .Lc_full
1:      mov rsi, [rbx]
        imul rsi, qword ptr [r15 + A6]
        lea rsi, [rbx + rsi + 24]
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
        mov eax, 1
        ret

.Lc_closed:
        xor eax, eax
        ret
.Lc_full:
        mov rax, -11
        ret
.Lc_epipe:
        mov rax, -32
        ret

# ---------------------------------------------------------------- tasks (OS threads)
#
# A task is an OS thread: clone with CLONE_VM, CLONE_THREAD and the kernel's thread id word (CLONE_PARENT_SETTID sets
# it, CLONE_CHILD_CLEARTID clears it and wakes its futex at the thread's exit). Its native stack (TSTK bytes, the
# lowest page is a guard page) and its runtime block (a copy of the spawner's block, TBLK bytes, with fresh buffers
# for every declared region and depth and stack budget at zero) are mapped at spawn. Regions are per task. The
# channel block (r15 + CHB), the virtual fd table (r15 + VFD) and the task table (r15 + TASKS) are pointers copied
# into every block: they are the shared state, and each one is accessed with atomic instructions or under the lock.
#
# The task table (mapped by the first TaskSpawn, when only the main thread exists; 8192 bytes): +0 lock (dword: the
# futex mutex of rt_lock), +8 progress (dword: the futex word of rt_wait), +16 nwait (threads asleep on the current
# progress word), +24 live (threads that have not ended, the main thread included), and 65 slots of 64 bytes at
# 64 + 64*i: +0 state (0 free, 1 running, 2 done), +8 gen (starts at 1; handle = gen << 16 | slot), +16 tid (the
# kernel's thread id), +24 result, +32 stack base, +40 runtime block. Slot 0 is the main thread.
#
# Ordering: every shared word (a channel, a slot, the counters) is read and written with the lock held. lock cmpxchg
# and xchg are full barriers on x86_64 (TSO), so the next acquirer sees what the last holder wrote. A worker writes its
# result before it takes the lock to mark its slot done, and a joiner reads the result after it saw the slot done.
# TaskSpawn fills in the new block and stack before the clone, so the new thread starts with its complete state.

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
        jmp rt_die

# rt_task_spawn: A0 = entry address of the worker, A1..A4 = its arguments (copied into the child block).
# rax = handle (gen << 16 | slot), or -11 (EAGAIN) when all 64 slots are in use or the kernel refuses a thread.
# The worker runs in its own thread; the spawner continues at once.
rt_task_spawn:
        mov rbx, [r15 + TASKS]
        test rbx, rbx
        jnz 1f
        mov esi, 8192
        call rt_mmap
        test rax, rax
        js .Loom
        mov [r15 + TASKS], rax
        mov rbx, rax
        mov qword ptr [rbx + 24], 1
        xor ecx, ecx
2:      mov rdx, rcx
        shl rdx, 6
        lea rdx, [rbx + rdx + 64]
        mov qword ptr [rdx + 8], 1
        inc rcx
        cmp rcx, 65
        jb 2b
        mov qword ptr [rbx + 64], 1
1:      call rt_lock
        mov ecx, 1
3:      mov rdx, rcx
        shl rdx, 6
        lea rdx, [rbx + rdx + 64]
        cmp qword ptr [rdx], 0
        je 4f
        inc rcx
        cmp rcx, 65
        jb 3b
        call rt_unlock
        mov rax, -11
        ret
4:      mov qword ptr [rdx], 1
        inc qword ptr [rbx + 24]
        mov r12, rcx
        mov r13, rdx
        call rt_unlock
        cmp qword ptr [r15 + BINDP], 0
        jne 9f
        lea rax, [r15 + BIND]
        mov [r15 + BINDP], rax
9:      mov rax, [r13 + 56]
        test rax, rax
        jnz 9f
        mov esi, TBLK
        call rt_mmap
        test rax, rax
        js .Loom
9:      mov r14, rax
        mov rdi, rax
        mov rsi, r15
        mov ecx, TBLK
        rep movsb
        mov qword ptr [r14], 0
        # the count of the call stack starts anew: 0, or W_START (x6/defs) in a program that counts frames and units
        # in one word, which is below 0 in the block just copied
        mov rax, [r14 + 40]
        sar rax, 63
        mov rcx, -17183014913
        and rax, rcx
        mov [r14 + 40], rax
        mov [r14 + TSLOT], r13
        mov qword ptr [r14 + CLGOT], 0
        mov qword ptr [r14 + OWN], 0
        xor ebx, ebx
5:      mov r9, rbx
        shl r9, 5
        cmp qword ptr [r15 + r9 + 80], 0
        je 7f
        mov rsi, [r15 + r9 + 80]
        imul rsi, qword ptr [r15 + r9 + 88]
        test rsi, rsi
        jnz 8f
        mov esi, 4096
8:      add rsi, 4095
        and rsi, -4096
        call rt_mmap
        test rax, rax
        js .Loom
        mov r9, rbx
        shl r9, 5
        mov [r14 + r9 + 64], rax
        mov qword ptr [r14 + r9 + 72], 0
        bts qword ptr [r14 + OWN], rbx
7:      inc rbx
        cmp rbx, 64
        jb 5b
        mov [r13 + 40], r14
        mov qword ptr [r13 + 16], 0
        mov rax, [r13 + 48]
        test rax, rax
        jnz 9f
        mov esi, TSTK
        call rt_mmap
        test rax, rax
        js .Loom
        mov [r13 + 48], rax
        mov rdi, rax
        mov esi, 4096
        xor edx, edx
        mov eax, 10
        syscall
        mov rax, [r13 + 48]
9:      mov [r13 + 32], rax
        mov rsi, [r13 + 32]
        add rsi, TSTK
        lea rdx, [r13 + 16]
        mov r10, rdx
        mov edi, 0x350F00
        xor r8d, r8d
        mov rbx, r15
        mov r15, r14
        mov eax, 56
        syscall
        test rax, rax
        jz .Lt_child
        mov r15, rbx
        js .Lt_clonefail
        mov rax, [r13 + 8]
        shl rax, 16
        or rax, r12
        ret

# .Lt_clonefail: the kernel refused the thread. The slot is still claimed: its block and stack are released first,
# then the slot is freed and the claim undone.
.Lt_clonefail:
        call rt_task_release
        call rt_lock
        mov rcx, [r15 + TASKS]
        dec qword ptr [rcx + 24]
        mov qword ptr [r13], 0
        call rt_progress
        call rt_unlock
        mov rax, -11
        ret

# .Lt_child: the first code of a task thread: r15 = its block, rsp = its stack top. Runs the worker, stores its
# result, marks the slot done and ends the thread (the kernel clears the thread id and wakes a joiner waiting on it).
.Lt_child:
        mov rdi, [r15 + A1]
        mov rsi, [r15 + A2]
        mov rdx, [r15 + A3]
        mov rcx, [r15 + A4]
        call qword ptr [r15 + A0]
        mov rbx, rax
        mov rdx, [r15 + TSLOT]
        mov [rdx + 24], rbx
        call rt_lock
        mov rdx, [r15 + TSLOT]
        mov qword ptr [rdx], 2
        mov rcx, [r15 + TASKS]
        dec qword ptr [rcx + 24]
        call rt_progress
        call rt_unlock
        xor edi, edi
        mov eax, 60
        syscall

# rt_task_join: A0 = handle -> rax = the worker's result; -3 (ESRCH) when the handle is not live, -35 (EDEADLK) when
# the task joins itself. Waits (rt_wait) until the worker is done, waits until its thread has ended (its tid is
# cleared), then releases its stack, its block and the buffers of its declared regions (the un-dropped regions are
# reclaimed here) and frees the slot (its gen advances).
rt_task_join:
        mov rbx, [r15 + A0]
        mov rcx, rbx
        and rcx, 65535
        mov r12, rbx
        shr r12, 16
        test rcx, rcx
        jz .Lj_esrch
        cmp rcx, 64
        ja .Lj_esrch
        mov r13, [r15 + TASKS]
        test r13, r13
        jz .Lj_esrch
        mov rdx, rcx
        shl rdx, 6
        lea r13, [r13 + rdx + 64]
1:      call rt_lock
        cmp qword ptr [r13], 0
        je .Lj_unlock_esrch
        cmp qword ptr [r13 + 8], r12
        jne .Lj_unlock_esrch
        cmp r13, qword ptr [r15 + TSLOT]
        je .Lj_unlock_edeadlk
        cmp qword ptr [r13], 2
        je 2f
        call rt_wait
        jmp 1b
2:      mov r14, [r13 + 40]
        mov r12, [r13 + 24]
        call rt_unlock
3:      mov eax, [r13 + 16]
        test eax, eax
        jz 4f
        lea rdi, [r13 + 16]
        mov edx, eax
        xor esi, esi
        xor r10d, r10d
        mov eax, 202
        syscall
        jmp 3b
4:      call rt_task_release
        call rt_lock
        mov qword ptr [r13], 0
        inc qword ptr [r13 + 8]
        call rt_unlock
        mov rax, r12
        ret
.Lj_esrch:
        mov rax, -3
        ret
.Lj_unlock_esrch:
        call rt_unlock
        mov rax, -3
        ret
.Lj_unlock_edeadlk:
        call rt_unlock
        mov rax, -35
        ret

# rt_task_release: unmaps a finished task's stack, the buffers of its declared regions and its block. r13 = its slot,
# r14 = its block; the slot is still claimed by the caller, so no other thread touches these fields. Clobbers rbx.
rt_task_release:
        mov rdi, [r13 + 32]
        add rdi, 4096
        mov esi, TSTK - 4096 - 65536
        mov edx, 4
        mov eax, 28
        syscall
        xor ebx, ebx
1:      mov r9, rbx
        shl r9, 5
        cmp qword ptr [r14 + r9 + 80], 0
        je 2f
        mov rsi, [r14 + r9 + 80]
        imul rsi, qword ptr [r14 + r9 + 88]
        test rsi, rsi
        jnz 3f
        mov esi, 4096
3:      add rsi, 4095
        and rsi, -4096
        mov rdi, [r14 + r9 + 64]
        mov eax, 11
        syscall
2:      inc rbx
        cmp rbx, 64
        jb 1b
        mov [r13 + 56], r14
        ret

# TaskSelf: rax = 0 on the main thread, else gen << 16 | slot of the running task (the handle its spawner got)
        .globl rt_task_self
rt_task_self:
        mov rax, [r15 + TSLOT]
        test rax, rax
        jz 1f
        mov rcx, rax
        sub rcx, [r15 + TASKS]
        sub rcx, 64
        shr rcx, 6
        mov rax, [rax + 8]
        shl rax, 16
        or rax, rcx
1:      ret

# SysCpuCount: the number of processors in the affinity mask of the thread, at least 1
        .globl rt_cpu_count
rt_cpu_count:
        sub rsp, 128
        mov eax, 204
        xor edi, edi
        mov esi, 128
        mov rdx, rsp
        syscall
        xor ecx, ecx
        test rax, rax
        jle 3f
1:      movzx edx, byte ptr [rsp + rax - 1]
2:      test edx, edx
        jz 4f
        lea esi, [rdx - 1]
        and edx, esi
        inc ecx
        jmp 2b
4:      dec rax
        jnz 1b
3:      add rsp, 128
        mov eax, ecx
        test eax, eax
        jnz 5f
        inc eax
5:      ret

# SysEventfd: A0 init (u32), A1 flags (EFD_SEMAPHORE 1, EFD_NONBLOCK 0x800; EFD_CLOEXEC is always set).
# Claims a guest fd in the VFD table with kind 4 (eventfd), as rt_epoll_create does with kind 3.
        .globl rt_eventfd
rt_eventfd:
        mov r14, [r15 + A0]
        mov r13, [r15 + A1]
        mov rax, r14
        shr rax, 32
        jnz .Lr_einval
        mov rax, 0x80801
        not rax
        test r13, rax
        jnz .Lr_einval
        or r13, 0x80000
        call rt_valloc
        test rax, rax
        js .Lr_ret
        mov rdi, r14
        mov rsi, r13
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

# rt_wake: rbx = channel header. Writes 1 to every eventfd bound to this channel (BIND table: 16 entries of
# [header address, guest fd]). Preserves all registers.
rt_wake:
        push r9
        bind_table r9
        cmp qword ptr [r9 + BINDN], 0
        je 4f
        push rax
        push rcx
        push rdx
        push rsi
        push rdi
        push r8
        push r10
        push r11
        xor r10d, r10d
1:      cmp r10, [r9 + BINDN]
        jae 3f
        mov r11, r10
        shl r11, 4
        cmp qword ptr [r9 + r11], rbx
        jne 2f
        mov r8, [r9 + r11 + 8]
        mov rcx, [r15 + VFD]
        movsxd rdi, dword ptr [rcx + r8*8]
        push 1
        mov rsi, rsp
        mov edx, 8
        mov eax, 1
        syscall
        pop rax
2:      inc r10
        jmp 1b
3:      pop r11
        pop r10
        pop r8
        pop rdi
        pop rsi
        pop rdx
        pop rcx
        pop rax
4:      pop r9
        ret

# ChanBindEventfd: A0 channel header address, A1 guest fd of an eventfd (VFD kind 4), or -1 to unbind the channel.
# A bind replaces an earlier bind of the same channel. Returns 0, -9 (EBADF), -22 (EINVAL), or -12 (ENOMEM: 16 binds in use).
rt_chan_bind:
        call rt_lock
        call .Lbind
        call rt_unlock
        ret
.Lbind:
        mov rbx, [r15 + A0]
        mov r8, [r15 + A1]
        cmp r8, -1
        je 8f
        cmp r8, 1024
        jae .Lr_ebadf
        mov rcx, [r15 + VFD]
        test rcx, rcx
        jz .Lr_ebadf
        lea rdx, [rcx + r8*8]
        mov eax, [rdx + 4]
        and eax, 15
        cmp eax, 4
        jne .Lr_einval
        bind_table r9
        mov r11, -1
        xor r10d, r10d
1:      cmp r10, 16
        jae 4f
        mov rdx, r10
        shl rdx, 4
        mov rax, [r9 + rdx]
        cmp rax, rbx
        je 3f
        test rax, rax
        jnz 2f
        cmp r11, -1
        jne 2f
        mov r11, r10
2:      inc r10
        jmp 1b
3:      mov r11, r10
        jmp 5f
4:      cmp r11, -1
        je .Lb_full
5:      mov rdx, r11
        shl rdx, 4
        mov [r9 + rdx], rbx
        mov [r9 + rdx + 8], r8
        inc r11
        cmp r11, [r9 + BINDN]
        jbe 6f
        mov [r9 + BINDN], r11
6:      xor eax, eax
        ret
8:      bind_table r9
        xor r10d, r10d
9:      cmp r10, 16
        jae 10f
        mov rdx, r10
        shl rdx, 4
        cmp qword ptr [r9 + rdx], rbx
        jne 11f
        mov qword ptr [r9 + rdx], 0
        mov qword ptr [r9 + rdx + 8], 0
11:     inc r10
        jmp 9b
10:     xor eax, eax
        ret
.Lb_full:
        mov rax, -12
        ret

# rt_unbind: gives back the buffers of the library after a call of a --shared export (normal return or trap). The bind
# (cg::sh_bind) wrote for buffer parameter j (0..2) a tag byte at UNB + j (0x80 | slot, plus 0x40 when the slot owned its
# buffer: OWN) and 32 bytes at UNB + 8 + 32*j: the caller's address, then base, length and capacity of the slot before
# the call. The slot that holds the caller's address now (a move can have changed it) gets that buffer. When no slot
# holds it (a receive replaced it, or a trap ended an inline call), the slot of the parameter gets its buffer back and
# the one it has now, which only its descriptor refers to, is unmapped. The element sizes must agree: two parameters can
# have one address when a length is 0. The tag is cleared, so a second call does nothing.
        .set UNB, 2456
        .globl rt_unbind
rt_unbind:
        xor ebx, ebx
1:      movzx r12d, byte ptr [r15 + rbx + UNB]
        test r12d, r12d
        jz 6f
        mov byte ptr [r15 + rbx + UNB], 0
        mov r13, rbx
        shl r13, 5
        lea r13, [r15 + r13 + UNB + 8]
        mov r14d, r12d
        and r14d, 63
        mov r8, r14
        shl r8, 5
        mov rdx, [r15 + r8 + 88]
        mov rax, [r13]
        xor ecx, ecx
2:      mov r9, rcx
        shl r9, 5
        cmp [r15 + r9 + 88], rdx
        jne 3f
        cmp [r15 + r9 + 64], rax
        je 5f
3:      inc ecx
        cmp ecx, 64
        jb 2b
        mov rdi, [r15 + r8 + 64]
        mov rsi, [r15 + r8 + 80]
        imul rsi, rdx
        test rsi, rsi
        jnz 4f
        mov esi, 4096
4:      mov eax, 11
        syscall
        mov ecx, r14d
        mov r9, rcx
        shl r9, 5
5:      mov rax, [r13 + 8]
        mov [r15 + r9 + 64], rax
        mov rax, [r13 + 16]
        mov [r15 + r9 + 72], rax
        mov rax, [r13 + 24]
        mov [r15 + r9 + 80], rax
        btr qword ptr [r15 + OWN], rcx
        test r12d, 64
        jz 6f
        bts qword ptr [r15 + OWN], rcx
6:      inc ebx
        cmp ebx, 3
        jb 1b
        ret

# ---- per-thread state of a --shared library
# Each host thread that calls an export has its own runtime block and Rul stack: the block is made on the thread's first
# call (cg::sh_init) and its address is kept in the thread's TLS word. The library image holds two process-wide words,
# the lock (dword) and the list head (+8); the list links every block through SHT_NEXT. The lock is taken only while a
# new thread links its block, never during a call. A block whose thread has ended is unmapped by the next first call of
# any thread: its thread id is gone (tgkill gives ESRCH) or it is the id of the thread making the first call, which has
# no block yet. A block of another process (fork) or one that spawned tasks (TASKS set: the tasks share its tables) is
# kept.
        .set SHT_LAND, 3840
        .set SHT_STK, 3848
        .set SHT_NEXT, 3856
        .set SHT_TID, 3864
        .set SHT_PID, 3872
        .set SHT_CHSZ, 3880
        .set SH_STKSZ, 0x4000000

# rt_sh_reclaim: rdi = the lock word of the library. Takes the lock, then unlinks and unmaps every block whose thread
# has ended. Returns with the lock held. Clobbers every register except rsp, rbp and r15.
        .globl rt_sh_reclaim
rt_sh_reclaim:
        mov rbx, rdi
1:      mov eax, 1
        xchg eax, dword ptr [rbx]
        test eax, eax
        jz 2f
        mov eax, 24
        syscall
        jmp 1b
2:      mov eax, 39
        syscall
        mov r12, rax
        mov eax, 186
        syscall
        mov r13, rax
        lea r14, [rbx + 8]
3:      mov r9, [r14]
        test r9, r9
        jz 6f
        cmp [r9 + SHT_PID], r12
        jne 5f
        cmp qword ptr [r9 + TASKS], 0
        jne 5f
        mov rsi, [r9 + SHT_TID]
        cmp rsi, r13
        je 4f
        mov rdi, r12
        xor edx, edx
        mov eax, 234
        syscall
        cmp rax, -3
        jne 5f
4:      mov rax, [r9 + SHT_NEXT]
        mov [r14], rax
        call rt_sh_free
        jmp 3b
5:      lea r14, [r9 + SHT_NEXT]
        jmp 3b
6:      ret

# rt_sh_free: r9 = a block no thread uses. Closes its open descriptors (guest fd 3 and up), unmaps the buffers of its declared regions, its
# channel block, its Rul stack and the block. Clobbers rax, rcx, rdx, rsi, rdi, r8, r10, r11.
rt_sh_free:
        mov rdx, [r9 + VFD]
        test rdx, rdx
        jz 2f
        mov r8d, 3
1:      mov eax, [rdx + r8*8 + 4]
        and eax, 15
        jz 3f
        movsxd rdi, dword ptr [rdx + r8*8]
        mov eax, 3
        push rdx
        syscall
        pop rdx
3:      inc r8
        cmp r8, 1024
        jb 1b
2:      xor r8d, r8d
4:      mov r10, r8
        shl r10, 5
        cmp qword ptr [r9 + r10 + 80], 0
        je 5f
        mov rsi, [r9 + r10 + 80]
        imul rsi, qword ptr [r9 + r10 + 88]
        test rsi, rsi
        jnz 6f
        mov esi, 4096
6:      add rsi, 4095
        and rsi, -4096
        mov rdi, [r9 + r10 + 64]
        mov eax, 11
        syscall
5:      inc r8
        cmp r8, 64
        jb 4b
        mov rdi, [r9 + CHB]
        test rdi, rdi
        jz 7f
        mov rsi, [r9 + SHT_CHSZ]
        mov eax, 11
        syscall
7:      mov rdi, [r9 + SHT_STK]
        sub rdi, SH_STKSZ
        mov esi, SH_STKSZ
        mov eax, 11
        syscall
        mov rdi, r9
        mov esi, TBLK
        mov eax, 11
        syscall
        ret

# rt_sh_link: rdi = the lock word of the library (held), r15 = the new block of this thread. Records the process and
# thread id in the block, puts it at the head of the list and releases the lock.
        .globl rt_sh_link
rt_sh_link:
        mov rbx, rdi
        mov eax, 39
        syscall
        mov [r15 + SHT_PID], rax
        mov eax, 186
        syscall
        mov [r15 + SHT_TID], rax
        mov rax, [rbx + 8]
        mov [r15 + SHT_NEXT], rax
        mov [rbx + 8], r15
        mov dword ptr [rbx], 0
        ret

# ---------------------------------------------------------------- deterministic scheduler (x64 --sched, rul test @sched)
#
# Everything from rt_sched_start on is a second blob (K_RTSCHED): x64 --sched copies it right after K_RTSYS, so the
# calls into the routines above stay relative. A program built without --sched does not have it (doc/design/rux-test.md,
# section 10). The tasks are still OS threads, but only one of them runs: the one whose slot number is in the word at
# TASKS+SCUR. It gives the turn away only at a synchronization point (a channel operation, TaskSpawn, TaskJoin, the end
# of a task), and the next one is chosen among the tasks that can run by the next number of the schedule tape, the
# second argument of the process (`t1.H.H...`, hexadecimal). Past the end of the tape the number is 0. The candidates
# are taken in the order of their slot numbers, starting with the running task when it may go on and with the one after
# it when it waits or polls, so 0 means `no switch` and a polling loop cannot starve the others. A task that has to wait
# is marked with the progress word of the moment and is not chosen again until that word changes; when no task can run
# the program ends with 75. The task table is mapped zeroed, so SCUR starts as slot 0 (the main thread), SPOS as `not
# read yet` and no task is marked.

        .set SCUR, 4224
        .set SPOS, 4232
        .set SBLK, 4240
        .set SM_POINT, 0
        .set SM_YIELD, 1
        .set SM_BLOCK, 2

rt_sched_start:

# rt_s_self: eax = the slot number of the running thread. Clobbers nothing else.
rt_s_self:
        mov rax, [r15 + TSLOT]
        test rax, rax
        jz 1f
        sub rax, [r15 + TASKS]
        sub rax, 64
        shr rax, 6
1:      ret

# rt_s_tape: rax = the next number of the schedule tape (lock held). Clobbers rcx, rdx, rsi, rdi.
rt_s_tape:
        mov rdi, [r15 + TASKS]
        mov rsi, [rdi + SPOS]
        test rsi, rsi
        jnz 2f
        lea rsi, [rip + .Ls_empty]
        cmp qword ptr [r15 + ARGC], 2
        jb 1f
        mov rsi, [r15 + ARGV]
        mov rsi, [rsi + 8]
        # past `t1`, to the first dot
1:      movzx eax, byte ptr [rsi]
        test eax, eax
        jz 2f
        cmp eax, '.'
        je 2f
        inc rsi
        jmp 1b
2:      xor eax, eax
        cmp byte ptr [rsi], '.'
        jne 6f
        inc rsi
3:      movzx ecx, byte ptr [rsi]
        lea edx, [rcx - '0']
        cmp edx, 9
        jbe 4f
        lea edx, [rcx - 'a']
        cmp edx, 5
        ja 6f
        add edx, 10
4:      shl rax, 4
        add rax, rdx
        inc rsi
        jmp 3b
6:      mov [rdi + SPOS], rsi
        ret
.Ls_empty:
        .byte 0

# rt_s_ready (lock held): rcx = a slot number -> ZF clear when that task can run. Clobbers rdx, rdi.
rt_s_ready:
        mov rdi, [r15 + TASKS]
        mov rdx, rcx
        shl rdx, 6
        cmp qword ptr [rdi + rdx + 64], 1
        jne 2f
        mov edx, [rdi + 8]
        inc rdx
        cmp qword ptr [rdi + rcx*8 + SBLK], rdx
        je 2f
        or edx, 1
        ret
2:      xor edx, edx
        ret

# rt_s_pick (lock held): edi = the mode. Gives the turn to the task that the tape chooses: writes SCUR and wakes the
# sleepers when it is another one. rax = 1 when a task was found, 0 when none can run. Clobbers rcx, rdx, rsi, rdi,
# r8 to r14.
rt_s_pick:
        mov r12d, edi
        call rt_s_self
        mov r13, rax
        # r8 = first offset from the running task, r9 = the number of candidates
        xor r8d, r8d
        cmp r12d, SM_POINT
        je 1f
        mov r8d, 1
1:      xor r9d, r9d
        mov r10, r8
2:      cmp r10, 65
        jae 5f
        call rt_s_slot
        call rt_s_ready
        jz 3f
        inc r9
3:      inc r10
        jmp 2b
5:      xor eax, eax
        test r9, r9
        jz 9f
        xor r14d, r14d
        cmp r9, 1
        je 6f
        call rt_s_tape
        xor edx, edx
        div r9
        mov r14, rdx
6:      mov r10, r8
7:      call rt_s_slot
        call rt_s_ready
        jz 8f
        test r14, r14
        jz 10f
        dec r14
8:      inc r10
        jmp 7b
10:     mov rdi, [r15 + TASKS]
        cmp dword ptr [rdi + SCUR], ecx
        je 11f
        mov dword ptr [rdi + SCUR], ecx
        lea rdi, [rdi + SCUR]
        mov esi, 1
        mov edx, 0x7fffffff
        mov eax, 202
        syscall
11:     mov eax, 1
9:      ret

# rt_s_slot: rcx = the slot number at offset r10 from the running task r13
rt_s_slot:
        lea rcx, [r13 + r10]
        cmp rcx, 65
        jb 1f
        sub rcx, 65
1:      ret

# rt_s_turn: sleeps until the turn is this task's, then removes its waiting mark. The lock is not held. Clobbers rax,
# rcx, rdx, rsi, rdi, r10, r11.
rt_s_turn:
        call rt_s_self
        mov r11, rax
1:      mov rdi, [r15 + TASKS]
        mov edx, [rdi + SCUR]
        cmp edx, r11d
        je 2f
        push r11
        lea rdi, [rdi + SCUR]
        xor esi, esi
        xor r10d, r10d
        mov eax, 202
        syscall
        pop r11
        jmp 1b
2:      mov qword ptr [rdi + r11*8 + SBLK], 0
        ret

# rt_s_switch (lock held): edi = the mode. Releases the lock and returns when the turn is this task's again. Without
# tasks there is nothing to switch to: a blocked operation then ends the program with 75.
rt_s_switch:
        cmp qword ptr [r15 + TASKS], 0
        jne 1f
        cmp edi, SM_BLOCK
        je 5f
        ret
1:      cmp edi, SM_BLOCK
        jne 2f
        call rt_s_self
        mov rcx, [r15 + TASKS]
        mov edx, [rcx + 8]
        inc rdx
        mov [rcx + rax*8 + SBLK], rdx
2:      push rdi
        call rt_s_pick
        pop rdi
        test rax, rax
        jnz 3f
        cmp edi, SM_BLOCK
        je 5f
3:      call rt_unlock
        jmp rt_s_turn
5:      mov edi, 75
        jmp rt_die

# rt_s_point: a synchronization point: any task that can run may go first
rt_s_point:
        cmp qword ptr [r15 + TASKS], 0
        je 9f
        call rt_lock
        mov edi, SM_POINT
        call rt_s_switch
9:      ret

.macro s_chan name, try
\name:
        call rt_s_point
1:      call rt_lock
        call \try
        cmp rax, -11
        jne 2f
        cmp qword ptr [r15 + A5], 0
        jne 3f
        mov edi, SM_BLOCK
        call rt_s_switch
        jmp 1b
2:      cmp rax, 1
        ja 4f
        call rt_progress
4:      call rt_unlock
        ret
3:      mov edi, SM_YIELD
        call rt_s_switch
        mov rax, -11
        ret
.endm

        # non-blocking without tasks: rt_s_switch returns with no lock to release
        s_chan rt_s_chan_send, .Lsend_try
        s_chan rt_s_chan_recv, .Lrecv_try
        s_chan rt_s_chan_send_r, .Lsend_r_try
        s_chan rt_s_chan_recv_r, .Lrecv_r_try

rt_s_chan_close:
        call rt_s_point
        jmp rt_chan_close

# rt_s_task_spawn: rt_task_spawn with the worker behind rt_s_child (its real entry goes to A5 of the block that the
# child gets a copy of), then a synchronization point
rt_s_task_spawn:
        mov rax, [r15 + A0]
        mov [r15 + A5], rax
        lea rax, [rip + rt_s_child]
        mov [r15 + A0], rax
        call rt_task_spawn
        push rax
        test rax, rax
        js 1f
        # the slot may have been used before: no waiting mark
        and eax, 65535
        mov rcx, [r15 + TASKS]
        mov qword ptr [rcx + rax*8 + SBLK], 0
1:      call rt_s_point
        pop rax
        ret

# rt_s_child: the first code of a task under the scheduler (called by .Lt_child with the arguments of the worker): waits
# for the turn, runs the worker, then ends the thread as .Lt_child does and gives the turn away
rt_s_child:
        push rcx
        push rdx
        push rsi
        push rdi
        push qword ptr [r15 + A5]
        call rt_s_turn
        pop rax
        pop rdi
        pop rsi
        pop rdx
        pop rcx
        sub rsp, 8
        call rax
        mov rbx, rax
        mov rdx, [r15 + TSLOT]
        mov [rdx + 24], rbx
        call rt_lock
        mov rdx, [r15 + TSLOT]
        mov qword ptr [rdx], 2
        mov rcx, [r15 + TASKS]
        dec qword ptr [rcx + 24]
        call rt_progress
        mov edi, SM_YIELD
        call rt_s_pick
        call rt_unlock
        xor edi, edi
        mov eax, 60
        syscall

# rt_s_task_join: waits under the scheduler until the worker of the handle is done, then rt_task_join, which does not
# wait on a channel word then (and gives the errors of a bad handle)
rt_s_task_join:
        call rt_s_point
1:      mov rbx, [r15 + A0]
        mov rcx, rbx
        and rcx, 65535
        shr rbx, 16
        test rcx, rcx
        jz rt_task_join
        cmp rcx, 64
        ja rt_task_join
        mov rdx, [r15 + TASKS]
        test rdx, rdx
        jz rt_task_join
        shl rcx, 6
        lea r13, [rdx + rcx + 64]
        call rt_lock
        cmp qword ptr [r13], 1
        jne 2f
        cmp qword ptr [r13 + 8], rbx
        jne 2f
        cmp r13, qword ptr [r15 + TSLOT]
        je 2f
        mov edi, SM_BLOCK
        call rt_s_switch
        jmp 1b
2:      call rt_unlock
        jmp rt_task_join
