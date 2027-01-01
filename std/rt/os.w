// std/rt/os.w: the platform layer, the only part of the runtime that
// differs between the targets (ct.build.target, stmt.if.static).
//
// linux-aarch64: Linux system calls (raw.syscall: svc #0 with x8 = n and
// x0..x5 = the arguments, returning x0, a negative errno on failure).
// c: the functions of the C shim (std/rt/c/body.c), which wrap the C
// library (and POSIX unless W_NO_POSIX).
//
// Files are numbered as on Linux: 0, 1 and 2 are the standard streams.
// Failures are negative Linux errno values on both targets (the shim maps
// its host's errno; sys.w errno_err maps them to errors).

C :: build_option("target") == "c"

// ---- linux-aarch64: system calls -------------------------------------------------------------

SYS_DUP3        :: 24
SYS_MKDIRAT     :: 34
SYS_UNLINKAT    :: 35
SYS_FCHMOD      :: 52
SYS_OPENAT      :: 56
SYS_CHDIR       :: 49
SYS_CLOSE       :: 57
SYS_PIPE2       :: 59
SYS_GETDENTS64  :: 61
SYS_READ        :: 63
SYS_WRITE       :: 64
SYS_NEWFSTATAT  :: 79
SYS_FSTAT       :: 80
SYS_EXIT_GROUP  :: 94
SYS_NANOSLEEP   :: 101
SYS_CLOCK_GETTIME :: 113
SYS_TGKILL      :: 131
SYS_RT_SIGACTION :: 134
SYS_RT_SIGPROCMASK :: 135
SYS_GETPID      :: 172
SYS_GETTID      :: 178
SYS_MUNMAP      :: 215
SYS_MREMAP      :: 216
SYS_MMAP        :: 222
SYS_CLONE       :: 220
SYS_EXECVE      :: 221
SYS_MPROTECT    :: 226
SYS_WAIT4       :: 260
SYS_RENAMEAT2   :: 276
SYS_GETRANDOM   :: 278

AT_FDCWD :: -100
O_CLOEXEC :: 0x80000

sys1 :: fn(n: int, a: int) -> int { unsafe { return raw.syscall(n, a, 0, 0, 0, 0, 0) } }
sys2 :: fn(n: int, a: int, b: int) -> int { unsafe { return raw.syscall(n, a, b, 0, 0, 0, 0) } }
sys3 :: fn(n: int, a: int, b: int, c: int) -> int { unsafe { return raw.syscall(n, a, b, c, 0, 0, 0) } }
sys4 :: fn(n: int, a: int, b: int, c: int, d: int) -> int { unsafe { return raw.syscall(n, a, b, c, d, 0, 0) } }
sys5 :: fn(n: int, a: int, b: int, c: int, d: int, e: int) -> int {
    unsafe { return raw.syscall(n, a, b, c, d, e, 0) }
}
sys6 :: fn(n: int, a: int, b: int, c: int, d: int, e: int, f: int) -> int {
    unsafe { return raw.syscall(n, a, b, c, d, e, f) }
}

// ---- c: the shim -----------------------------------------------------------------------------

c_map      :: #foreign "w_os_map" unsafe fn(n: int) -> rawptr
c_unmap    :: #foreign "w_os_unmap" unsafe fn(p: rawptr)
c_write    :: #foreign "w_os_write" unsafe fn(fd: int, p: rawptr, n: int) -> int
c_read     :: #foreign "w_os_read" unsafe fn(fd: int, p: rawptr, n: int) -> int
c_error    :: #foreign "w_os_error" unsafe fn() -> int
c_open     :: #foreign "w_os_open" unsafe fn(path: rawptr, mode: int) -> int
c_close    :: #foreign "w_os_close" unsafe fn(fd: int) -> int
c_size     :: #foreign "w_os_size" unsafe fn(fd: int, out: rawptr) -> int
c_remove   :: #foreign "w_os_remove" unsafe fn(path: rawptr) -> int
c_dir_open :: #foreign "w_os_dir_open" unsafe fn(path: rawptr) -> int
c_dir_next :: #foreign "w_os_dir_next" unsafe fn(p: rawptr, cap: int) -> int
c_dir_close :: #foreign "w_os_dir_close" unsafe fn()
c_clock    :: #foreign "w_os_clock" unsafe fn(id: int, out: rawptr)
c_getenv   :: #foreign "w_os_getenv" unsafe fn(name: rawptr) -> rawptr
c_stat     :: #foreign "w_os_stat" unsafe fn(path: rawptr, out: rawptr) -> int
c_mkdir    :: #foreign "w_os_mkdir" unsafe fn(path: rawptr) -> int
c_rename   :: #foreign "w_os_rename" unsafe fn(from: rawptr, to: rawptr) -> int
c_sleep    :: #foreign "w_os_sleep" unsafe fn(sec: int, nsec: int)
c_random   :: #foreign "w_os_random" unsafe fn(p: rawptr, n: int) -> int
c_pipe     :: #foreign "w_os_pipe" unsafe fn(out: rawptr) -> int
c_adopt    :: #foreign "w_os_adopt" unsafe fn(fd: int, write: bool) -> int
c_rclose   :: #foreign "w_os_rclose" unsafe fn(fd: int)
c_rread    :: #foreign "w_os_rread" unsafe fn(fd: int, p: rawptr, n: int) -> int
c_rwrite   :: #foreign "w_os_rwrite" unsafe fn(fd: int, p: rawptr, n: int)
c_ropen    :: #foreign "w_os_ropen" unsafe fn(path: rawptr, write: bool) -> int
c_fork     :: #foreign "w_os_fork" unsafe fn() -> int
c_dup2     :: #foreign "w_os_dup2" unsafe fn(fd: int, to: int) -> int
c_chdir    :: #foreign "w_os_chdir" unsafe fn(path: rawptr) -> int
c_execve   :: #foreign "w_os_execve" unsafe fn(path: rawptr, argv: rawptr, envp: rawptr) -> int
c_exit_now :: #foreign "w_os_exit_now" unsafe fn(code: int)
c_waitpid  :: #foreign "w_os_waitpid" unsafe fn(pid: int, out: rawptr) -> int
c_exit     :: #foreign "w_os_exit" unsafe fn(code: int)
c_abort    :: #foreign "w_os_abort" unsafe fn()
c_cs       :: #foreign "w_os_cs" unsafe fn() -> u32
c_us       :: #foreign "w_os_us" unsafe fn() -> u32
c_stack    :: #foreign "w_os_stack" unsafe fn(reserve: bool)
c_test     :: #foreign "w_os_test" unsafe fn(i: int, sys: rawptr) -> bool
c_resume   :: #foreign "w_os_resume" unsafe fn()

// ---- start-up ----------------------------------------------------------------------------------

// The platform's part of start-up (rt.w start).
platform_init :: fn(st: *State, a: uint, b: uint) {
    if C {
        st.argc = cast(int, a)
        st.argv = b
        return
    }
    // generated code checks sp against stack_lim; 1 MiB of reserve below
    // it for the trap path, 64 KiB of guard at the bottom
    _ = sys3(SYS_MPROTECT, cast(int, b), 65536, 0)
    st.stack_base = b
    st.stack_lim0 = b + 0x110000
    st.stack_lim = st.stack_lim0
    st.argc = cast(int, ld64(a))
    st.argv = a + 8
    st.envp = a + 8 * cast(uint, st.argc + 2)
}

// ---- memory ------------------------------------------------------------------------------------

// Fresh zeroed memory, 16-aligned (linux: a multiple of 64 KiB); 0 when out
// of memory.
map :: fn(n: int) -> uint {
    if C { unsafe { return cast(uint, c_map(n)) } }
    r := sys6(SYS_MMAP, 0, round(n, 65536), 3, 0x22, -1, 0)
    if r < 0 && r > -4096 { return 0 }
    return cast(uint, r)
}

// Returns the n bytes at p (from map or remap).
unmap :: fn(p: uint, n: int) {
    if C {
        unsafe { c_unmap(cast(rawptr, p)) }
        return
    }
    _ = sys2(SYS_MUNMAP, cast(int, p), round(n, 65536))
}

// Grows the memory at p from n to m bytes (it may move; the new bytes are
// zero); 0 when out of memory.
remap :: fn(p: uint, n: int, m: int) -> uint {
    if C {
        q := map(m)
        if q != 0 {
            mcopy(q, p, n)
            unmap(p, n)
        }
        return q
    }
    r := sys6(SYS_MREMAP, cast(int, p), round(n, 65536), round(m, 65536), 1, 0, 0)
    if r < 0 && r > -4096 { return 0 }
    return cast(uint, r)
}

round :: fn(n: int, k: int) -> int { return (n + k - 1) / k * k }

// ---- files -------------------------------------------------------------------------------------

// Writes all of the n bytes at p to fd; false on failure.
write_fd :: fn(fd: int, p: uint, n: int) -> bool { return write_fd_errno(fd, p, n) == 0 }

// Writes the n bytes at p to fd: 0, or the (Linux) errno of the failure.
write_fd_errno :: fn(fd: int, p: uint, n: int) -> int {
    if C { unsafe { return -c_write(fd, cast(rawptr, p), n) } }
    done := 0
    while done < n {
        r := sys3(SYS_WRITE, fd, cast(int, p) + done, n - done)
        if r == -4 { continue }
        if r < 0 { return -r }
        if r == 0 { return 5 }     // EIO
        done += r
    }
    return 0
}

// Reads into the n bytes at p until they are full or at end of file: the
// number of bytes read, and the errno of a failure (0: none).
read_fd :: fn(fd: int, p: uint, n: int) -> (int, int) {
    if C {
        unsafe {
            got := c_read(fd, cast(rawptr, p), n)
            if got < n { return got, c_error() }
            return got, 0
        }
    }
    got := 0
    while got < n {
        r := sys3(SYS_READ, fd, cast(int, p) + got, n - got)
        if r == -4 { continue }
        if r < 0 { return got, -r }
        if r == 0 { break }
        got += r
    }
    return got, 0
}

// Opens the file at the NUL-terminated path p: its fd, or -errno (a
// directory, for any mode: -EISDIR).  write_executable adds an execute bit
// for each read bit of the file's mode (core.fs.executable).
open_fd :: fn(st: *State, p: uint, mode: core.OpenMode) -> int {
    if C { unsafe { return c_open(cast(rawptr, p), cast(int, mode)) } }
    flags := 0x80000
    switch mode {
    case .read: flags |= 0
    case .write_create, .write_executable: flags |= 1 | 0x40 | 0x200
    case .append: flags |= 1 | 0x40 | 0x400
    }
    fd := sys4(SYS_OPENAT, AT_FDCWD, cast(int, p), flags, 438)
    if fd < 0 { return fd }
    sb := scratch(st)
    if sys2(SYS_FSTAT, fd, cast(int, sb)) == 0 {
        m := ld32(sb + 16)
        if m & 61440 == 16384 {
            _ = sys1(SYS_CLOSE, fd)
            return -21
        }
        if mode == .write_executable { _ = sys2(SYS_FCHMOD, fd, cast(int, m & 4095 | (m & 292) >> 2)) }
    }
    return fd
}

// 0 or -errno.
close_fd :: fn(fd: int) -> int {
    if C { unsafe { return c_close(fd) } }
    r := sys1(SYS_CLOSE, fd)
    if r < 0 { return r }
    return 0
}

// The size of the open file fd, or -errno.
size_fd :: fn(st: *State, fd: int) -> int {
    sb := scratch(st)
    if C {
        unsafe {
            r := c_size(fd, cast(rawptr, sb))
            if r < 0 { return r }
        }
    } else {
        r := sys2(SYS_FSTAT, fd, cast(int, sb))
        if r != 0 { return r }
        sb += 48
    }
    return bitcast(i64, ld64(sb))
}

// Removes the file or empty directory at the NUL-terminated path p; 0 or -errno.
remove_path :: fn(p: uint) -> int {
    if C { unsafe { return c_remove(cast(rawptr, p)) } }
    r := sys3(SYS_UNLINKAT, AT_FDCWD, cast(int, p), 0)
    if r == -21 { r = sys3(SYS_UNLINKAT, AT_FDCWD, cast(int, p), 0x200) }
    if r < 0 { return r }
    return 0
}

// The names in the directory at the NUL-terminated path p, except . and ..,
// in the order the platform gives them: their bytes appended to names, and
// (offset << 16 | length) of each to offs.  0 or -errno.
dir_names :: fn(p: uint, names: *Buf, offs: *Buf) -> int {
    d: Buf
    defer buf_free(&d)
    buf_reserve(&d, 65536)
    if C {
        unsafe {
            r := c_dir_open(cast(rawptr, p))
            if r < 0 { return r }
            while true {
                nl := c_dir_next(cast(rawptr, d.p), d.cap)
                if nl <= 0 { break }
                add_name(names, offs, d.p, nl)
            }
            c_dir_close()
        }
        return 0
    }
    fd := sys4(SYS_OPENAT, AT_FDCWD, cast(int, p), 0x80000 | 0x4000, 0)
    if fd < 0 { return fd }
    while true {
        r := sys3(SYS_GETDENTS64, fd, cast(int, d.p), 65536)
        if r < 0 {
            _ = sys1(SYS_CLOSE, fd)
            return r
        }
        if r == 0 { break }
        at := 0
        while at < r {
            e := d.p + cast(uint, at)
            add_name(names, offs, e + 19, cstr_len(e + 19))
            at += cast(int, ld16(e + 16))
        }
    }
    _ = sys1(SYS_CLOSE, fd)
    return 0
}

add_name :: fn(names: *Buf, offs: *Buf, nm: uint, nl: int) {
    if nl == 1 && ld8(nm) == '.' || nl == 2 && ld8(nm) == '.' && ld8(nm + 1) == '.' { return }
    buf_push_u64(offs, cast(u64, names.n) << 16 | cast(u64, nl))
    buf_put(names, nm, nl)
}

// What the NUL-terminated path p names, into the scratch memory: (kind:
// 0 a file, 1 a directory, 2 other; size; mtime in nanoseconds) as three
// u64 at sb.  0 or -errno.
stat_path :: fn(st: *State, p: uint, sb: uint) -> int {
    if C { unsafe { return c_stat(cast(rawptr, p), cast(rawptr, sb)) } }
    t := sb + 64
    r := sys4(SYS_NEWFSTATAT, AT_FDCWD, cast(int, p), cast(int, t), 0)
    if r < 0 { return r }
    m := ld32(t + 16) & 61440
    k: u64 = 2
    if m == 32768 { k = 0 }
    if m == 16384 { k = 1 }
    st64(sb, k)
    st64(sb + 8, ld64(t + 48))
    st64(sb + 16, cast(u64, bitcast(i64, ld64(t + 88)) *% 1_000_000_000 +% bitcast(i64, ld64(t + 96))))
    return 0
}

// Creates the directory at the NUL-terminated path p; 0 or -errno.
mkdir_path :: fn(p: uint) -> int {
    if C { unsafe { return c_mkdir(cast(rawptr, p)) } }
    r := sys3(SYS_MKDIRAT, AT_FDCWD, cast(int, p), 511)
    if r < 0 { return r }
    return 0
}

// Renames the NUL-terminated path p to q, replacing a file at q; 0 or -errno.
rename_path :: fn(p: uint, q: uint) -> int {
    if C { unsafe { return c_rename(cast(rawptr, p), cast(rawptr, q)) } }
    r := sys5(SYS_RENAMEAT2, AT_FDCWD, cast(int, p), AT_FDCWD, cast(int, q), 0)
    if r < 0 { return r }
    return 0
}

// ---- processes (sys.w rt_spawn, rt_wait) -------------------------------------------------------
//
// Raw descriptors are the system's (on c not the shim's numbering of
// open_fd; adopt_fd turns one into that).

// A pipe whose ends close on exec: (read end, write end, 0), or (_, _, -errno).
pipe_fds :: fn(st: *State) -> (int, int, int) {
    sb := scratch(st)
    r := 0
    if C {
        unsafe { r = c_pipe(cast(rawptr, sb)) }
        if r < 0 { return 0, 0, r }
        return bitcast(i64, ld64(sb)), bitcast(i64, ld64(sb + 8)), 0
    }
    r = sys2(SYS_PIPE2, cast(int, sb), O_CLOEXEC)
    if r < 0 { return 0, 0, r }
    return cast(int, ld32(sb)), cast(int, ld32(sb + 4)), 0
}

// The raw descriptor fd as a descriptor of open_fd's numbering (read_fd,
// write_fd, close_fd), or -errno; on failure fd is closed.
adopt_fd :: fn(fd: int, write: bool) -> int {
    if C { unsafe { return c_adopt(fd, write) } }
    return fd
}

raw_close :: fn(fd: int) {
    if C {
        unsafe { c_rclose(fd) }
        return
    }
    _ = sys1(SYS_CLOSE, fd)
}

// Starts a program: its process id, or -errno.  cands: n NUL-terminated
// paths one after another, tried in order (a PATH search); argv and envp:
// the addresses of 0-terminated arrays of the addresses of NUL-terminated
// strings (envp 0: the parent's environment); dir: 0 or a NUL-terminated
// directory to change to; fds[i]: the raw descriptor that becomes the
// child's descriptor i, -1 for /dev/null, -2 to inherit it.
spawn_raw :: fn(st: *State, cands: uint, n: int, argv: uint, envp: uint, dir: uint, fds: [3]int) -> int {
    e0, e1, e := pipe_fds(st)
    if e < 0 { return e }
    pid := 0
    if C {
        unsafe { pid = c_fork() }
    } else {
        pid = sys5(SYS_CLONE, 17, 0, 0, 0, 0)
    }
    if pid == 0 { child_exec(st, e1, cands, n, argv, envp, dir, fds) }
    raw_close(e1)
    if pid < 0 {
        raw_close(e0)
        return pid
    }
    // the child writes its errno to the pipe if it cannot exec; the end
    // closes on exec otherwise
    sb := scratch(st)
    got := raw_read(e0, sb, 8)
    raw_close(e0)
    if got == 8 {
        r := bitcast(i64, ld64(sb))
        _, _ = wait_pid(st, pid)
        return r
    }
    return pid
}

// The child's side of spawn_raw: never returns.
child_exec :: fn(st: *State, ep: int, cands: uint, n: int, argv: uint, envp: uint, dir: uint, fds: [3]int) {
    r := 0
    for i in 0..3 {
        fd := fds[i]
        if fd == -1 {
            fd = raw_open(str_addr("/dev/null\x00"), i > 0)
            if fd < 0 { child_fail(st, ep, fd) }
        }
        if fd >= 0 && fd != i {
            r = dup_fd(fd, i)
            if r < 0 { child_fail(st, ep, r) }
        }
    }
    if dir != 0 {
        if C {
            unsafe { r = c_chdir(cast(rawptr, dir)) }
        } else {
            r = sys1(SYS_CHDIR, cast(int, dir))
        }
        if r < 0 { child_fail(st, ep, r) }
    }
    err := -2
    denied := false
    p := cands
    for k in 0..n {
        if C {
            unsafe { r = c_execve(cast(rawptr, p), cast(rawptr, argv), cast(rawptr, envp)) }
        } else {
            e := envp
            if e == 0 { e = st.envp }
            r = sys3(SYS_EXECVE, cast(int, p), cast(int, argv), cast(int, e))
        }
        // a PATH search goes on past missing files and denied ones (execvp)
        if r == -13 {
            denied = true
        } else if r != -2 && r != -20 {
            err = r
            break
        }
        p += cast(uint, cstr_len(p) + 1)
    }
    if err == -2 && denied { err = -13 }
    child_fail(st, ep, err)
}

child_fail :: fn(st: *State, ep: int, err: int) {
    sb := scratch(st)
    st64(sb, bitcast(u64, cast(i64, err)))
    if C {
        unsafe {
            c_rwrite(ep, cast(rawptr, sb), 8)
            c_exit_now(127)
        }
    }
    _ = sys3(SYS_WRITE, ep, cast(int, sb), 8)
    while true { _ = sys1(SYS_EXIT_GROUP, 127) }
}

raw_read :: fn(fd: int, p: uint, n: int) -> int {
    if C { unsafe { return c_rread(fd, cast(rawptr, p), n) } }
    while true {
        r := sys3(SYS_READ, fd, cast(int, p), n)
        if r != -4 { return r }
    }
    return 0
}

raw_open :: fn(p: uint, write: bool) -> int {
    if C { unsafe { return c_ropen(cast(rawptr, p), write) } }
    fl := 0
    if write { fl = 1 }
    return sys4(SYS_OPENAT, AT_FDCWD, cast(int, p), fl, 0)
}

dup_fd :: fn(fd: int, to: int) -> int {
    if C { unsafe { return c_dup2(fd, to) } }
    return sys3(SYS_DUP3, fd, to, 0)
}

// Waits for the child pid to end: (its wait status, 0), or (_, -errno).
wait_pid :: fn(st: *State, pid: int) -> (int, int) {
    sb := scratch(st)
    r := 0
    if C {
        unsafe { r = c_waitpid(pid, cast(rawptr, sb)) }
    } else {
        r = -4
        while r == -4 { r = sys4(SYS_WAIT4, pid, cast(int, sb), 0, 0) }
    }
    if r < 0 { return 0, r }
    return cast(int, ld32(sb)), 0
}

// ---- clocks, sleep, random bytes, environment, exit -----------------------------------------

// Nanoseconds of clock id (0 the wall clock, 1 the monotonic clock).
clock_ns :: fn(id: int) -> i64 {
    st := state()
    sb := scratch(st)
    if C {
        unsafe { c_clock(id, cast(rawptr, sb)) }
        return bitcast(i64, ld64(sb))
    }
    _ = sys2(SYS_CLOCK_GETTIME, id, cast(int, sb))
    return bitcast(i64, ld64(sb)) *% 1_000_000_000 +% bitcast(i64, ld64(sb + 8))
}

// Waits at least ns nanoseconds (ns > 0).
sleep_ns :: fn(ns: i64) {
    sec := ns / 1_000_000_000
    nsec := ns % 1_000_000_000
    if C {
        unsafe { c_sleep(sec, nsec) }
        return
    }
    st := state()
    sb := scratch(st)
    st64(sb, bitcast(u64, sec))
    st64(sb + 8, bitcast(u64, nsec))
    // the remaining time is written back on EINTR
    while sys2(SYS_NANOSLEEP, cast(int, sb), cast(int, sb)) == -4 { }
}

// Fills the n bytes at p with random bytes from the system; 0 or -errno.
random_fill :: fn(p: uint, n: int) -> int {
    if C { unsafe { return c_random(cast(rawptr, p), n) } }
    got := 0
    while got < n {
        r := sys3(SYS_GETRANDOM, cast(int, p) + got, n - got, 0)
        if r == -4 { continue }
        if r < 0 { return r }
        got += r
    }
    return 0
}

// The address of the NUL-terminated value of environment variable name (it
// contains no NUL), or 0.
env_value :: fn(st: *State, name: string) -> uint {
    if C {
        tmp: Buf
        p := cpath(st, &tmp, name)
        defer buf_free(&tmp)
        unsafe { return cast(uint, c_getenv(cast(rawptr, p))) }
    }
    np := str_addr(name)
    nl := len(name)
    e := st.envp
    while true {
        s := cast(uint, ld64(e))
        if s == 0 { break }
        e += 8
        m := true
        for i in 0..nl {
            if ld8(s + cast(uint, i)) != ld8(np + cast(uint, i)) {
                m = false
                break
            }
        }
        if m && ld8(s + cast(uint, nl)) == '=' { return s + cast(uint, nl + 1) }
    }
    return 0
}

exit :: fn(code: int) {
    while true {
        if C {
            unsafe { c_exit(code) }
        } else {
            _ = sys1(SYS_EXIT_GROUP, code)
        }
    }
}

// SIGABRT (linux: its default action restored first), else exit status 134.
abort :: fn() {
    if C {
        unsafe { c_abort() }
        exit(134)
        return
    }
    st := state()
    act := scratch(st)
    mfill(act, 0, 32)
    _ = sys4(SYS_RT_SIGACTION, 6, cast(int, act), 0, 8)
    st64(act, 1 << 5)
    _ = sys4(SYS_RT_SIGPROCMASK, 1, cast(int, act), 0, 8)
    _ = sys3(SYS_TGKILL, sys1(SYS_GETPID, 0), sys1(SYS_GETTID, 0), 6)
    exit(134)
}

// ---- call sites (trap.w) -----------------------------------------------------------------------

// The site of the call that entered the function whose frame pointer is
// f: the caller of a runtime function that asks with f = fp() (requires,
// frame region).  c: the shim's w_cs, which generated code sets before
// such calls.
entry_site :: fn(st: *State, f: uint) -> u32 {
    if C { unsafe { return c_cs() } }
    return caller_site(st, cast(uint, ld64(f)))
}

// The site of the call of the runtime function whose frame pointer is f
// (bad free, poison functions).  c: w_cs.
call_site :: fn(st: *State, f: uint) -> u32 {
    if C { unsafe { return c_cs() } }
    return caller_site(st, f)
}

// The site of the innermost call outside std on the chain starting at
// frame f (leak reports).  c: the shim's w_us, which the generated code of
// test builds maintains.
user_site :: fn(st: *State, f: uint) -> u32 {
    if C { unsafe { return c_us() } }
    return user_call(st, f)
}

// The trap path may use the stack reserve (stack_reserve), until the test
// runner resumes (stack_restore).
stack_reserve :: fn(st: *State) {
    if C {
        unsafe { c_stack(true) }
        return
    }
    st.stack_lim = st.stack_base + 0x20000
}

stack_restore :: fn(st: *State) {
    if C {
        unsafe { c_stack(false) }
        return
    }
    st.stack_lim = st.stack_lim0
}

// ---- tests (test.w) ----------------------------------------------------------------------------

TestFn :: fn(sys: *System)

// Runs test i (its entry e of the test table): false when a trap resumed
// the runner (resume).
run_test :: fn(st: *State, e: uint, i: int, sys: *System) -> bool {
    if C {
        st.tsys = sys
        unsafe { return c_test(i, raw.block_of(&st.tsys).addr) }
    }
    if ctx_save(ctx_addr(st)) != 0 { return false }
    unsafe {
        f := raw.load(TestFn, cast(rawptr, e + 8))
        f(sys)
    }
    return true
}

// Back to run_test, which returns false.
resume :: fn(st: *State) {
    if C {
        unsafe { c_resume() }
        return
    }
    ctx_restore(ctx_addr(st), 1)
}

ctx_addr :: fn(st: *State) -> uint {
    unsafe { return cast(uint, raw.block_of(&st.ctx).addr) }
}

// 256 bytes of scratch memory in the state.
scratch :: fn(st: *State) -> uint {
    unsafe { return cast(uint, raw.block_of(&st.scratch).addr) }
}
