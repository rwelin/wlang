// std/rt — the runtime of the linux-aarch64 target (docs/native-aarch64.md).
//
// Internal: not part of the std API (spec §18).  The native code generator
// compiles this module with every program and calls the functions listed
// in compiler/src/native/native.w (RT_NAMES) directly; the functions below
// marked "intrinsic" have placeholder bodies and are compiled inline.
//
// There are no module variables in W: the runtime's state is one `State`
// in memory obtained from the kernel, whose address is in TPIDR_EL0
// (`tp()`); it carries a static header (generation 0), so ordinary checked
// references reach it.  Its first field is the stack limit the generated
// code compares the stack pointer with.
//
// Files: rt.w (state, program info, system calls, start-up and exit),
// trap.w (reports and the panic path), heap.w (the runtime allocator),
// frame.w (the frame region), sys.w (the System), test.w (the test
// runner), instr.w (instrumentation), buf.w (byte buffers).  The text
// of every report is written by std/rt/report, which the interpreter
// shares.
core   :: import "std/core"
raw    :: import "std/raw"
report :: import "std/rt/report"

// ---- intrinsics ---------------------------------------------------------------------------

// The other intrinsics (Linux system calls are raw.syscall, spec
// std.raw.syscall: svc #0 with x8 = n and x0..x5 = the arguments, returning
// x0, a negative errno on failure).
// TPIDR_EL0.
tp :: fn() -> uint { return 0 }
set_tp :: fn(p: uint) { }
// The frame pointer (x29) of the calling function.
fp :: fn() -> uint { return 0 }
// Saves the callee-saved registers, sp, fp and a resume address in
// buf[0..168); returns 0, or v when ctx_restore(buf, v) resumes it.
ctx_save :: fn(buf: uint) -> int { return 0 }
ctx_restore :: fn(buf: uint, v: int) { }
// The address of the program info table.
info :: fn() -> uint { return 0 }

// ---- system calls -------------------------------------------------------------------------

SYS_UNLINKAT    :: 35
SYS_FCHMOD      :: 52
SYS_OPENAT      :: 56
SYS_CLOSE       :: 57
SYS_GETDENTS64  :: 61
SYS_READ        :: 63
SYS_WRITE       :: 64
SYS_FSTAT       :: 80
SYS_EXIT_GROUP  :: 94
SYS_CLOCK_GETTIME :: 113
SYS_TGKILL      :: 131
SYS_RT_SIGACTION :: 134
SYS_RT_SIGPROCMASK :: 135
SYS_GETPID      :: 172
SYS_GETTID      :: 178
SYS_MUNMAP      :: 215
SYS_MREMAP      :: 216
SYS_MMAP        :: 222
SYS_MPROTECT    :: 226

AT_FDCWD :: -100

sys1 :: fn(n: int, a: int) -> int { unsafe { return raw.syscall(n, a, 0, 0, 0, 0, 0) } }
sys2 :: fn(n: int, a: int, b: int) -> int { unsafe { return raw.syscall(n, a, b, 0, 0, 0, 0) } }
sys3 :: fn(n: int, a: int, b: int, c: int) -> int { unsafe { return raw.syscall(n, a, b, c, 0, 0, 0) } }
sys4 :: fn(n: int, a: int, b: int, c: int, d: int) -> int { unsafe { return raw.syscall(n, a, b, c, d, 0, 0) } }
sys6 :: fn(n: int, a: int, b: int, c: int, d: int, e: int, f: int) -> int {
    unsafe { return raw.syscall(n, a, b, c, d, e, f) }
}

// Fresh zeroed memory (a multiple of 64 KiB); 0 when out of memory.
map :: fn(n: int) -> uint {
    r := sys6(SYS_MMAP, 0, round(n, 65536), 3, 0x22, -1, 0)
    if r < 0 && r > -4096 { return 0 }
    return cast(uint, r)
}

unmap :: fn(p: uint, n: int) { _ = sys2(SYS_MUNMAP, cast(int, p), round(n, 65536)) }

// Grows the mapping at p from n to m bytes (it may move); 0 when out of memory.
remap :: fn(p: uint, n: int, m: int) -> uint {
    r := sys6(SYS_MREMAP, cast(int, p), round(n, 65536), round(m, 65536), 1, 0, 0)
    if r < 0 && r > -4096 { return 0 }
    return cast(uint, r)
}

round :: fn(n: int, k: int) -> int { return (n + k - 1) / k * k }

// Writes all of b[0..n) to fd; false on failure.
write_fd :: fn(fd: int, p: uint, n: int) -> bool {
    done := 0
    while done < n {
        r := sys3(SYS_WRITE, fd, cast(int, p) + done, n - done)
        if r == -4 { continue }
        if r <= 0 { return false }
        done += r
    }
    return true
}

exit :: fn(code: int) {
    while true { _ = sys1(SYS_EXIT_GROUP, code) }
}

// ---- memory access ------------------------------------------------------------------------

ld8 :: fn(p: uint) -> u8 { unsafe { return raw.load(u8, cast(rawptr, p)) } }
ld16 :: fn(p: uint) -> u16 { unsafe { return raw.load(u16, cast(rawptr, p)) } }
ld32 :: fn(p: uint) -> u32 { unsafe { return raw.load(u32, cast(rawptr, p)) } }
ld64 :: fn(p: uint) -> u64 { unsafe { return raw.load(u64, cast(rawptr, p)) } }
st8 :: fn(p: uint, v: u8) { unsafe { raw.store(cast(rawptr, p), v) } }
st32 :: fn(p: uint, v: u32) { unsafe { raw.store(cast(rawptr, p), v) } }
st64 :: fn(p: uint, v: u64) { unsafe { raw.store(cast(rawptr, p), v) } }
mcopy :: fn(dst: uint, src: uint, n: int) {
    if n > 0 { unsafe { raw.copy(cast(rawptr, dst), cast(rawptr, src), n) } }
}
mfill :: fn(dst: uint, b: u8, n: int) {
    if n > 0 { unsafe { raw.fill(cast(rawptr, dst), b, n) } }
}

// The address of the bytes of s (generation-checked when s is not empty).
str_addr :: fn(s: string) -> uint {
    if len(s) == 0 { return 0 }
    unsafe {
        b := raw.string_block(s)
        _ = s[0]
        return cast(uint, b.addr)
    }
}

slice_addr :: fn(s: []u8) -> uint {
    if len(s) == 0 { return 0 }
    unsafe { return cast(uint, raw.slice_block(s).addr) }
}

// ---- state --------------------------------------------------------------------------------

// Size classes of the heap (heap.w).
NCLS :: 152

State :: struct {
    stack_lim: uint     // generated code: sp must stay at or above this (offset 0)
    stack_base: uint    // the lowest address of the stack mapping
    stack_lim0: uint    // the normal limit (stack_lim is lowered while reporting)
    info:      uint
    text:      uint     // the static data's texts
    static_h:  uint     // the static data's header
    code:      uint
    code_end:  uint
    sites:     uint
    calls:     uint
    ncalls:    int
    argc:      int
    argv:      uint
    envp:      uint
    testing:   bool
    instrument: bool
    // reports, and the Writers of rep, msg, out and tout (start)
    rep:       Buf
    msg:       Buf
    out:       Buf      // stdout buffer
    repw:      core.Writer
    msgw:      core.Writer
    outw:      core.Writer
    toutw:     core.Writer
    // heap
    freel:     [152]uint
    live_first: uint
    live_last: uint
    seq:       u64
    hs:        uint     // the set of every heap header (open addressing)
    hs_cap:    int
    hs_n:      int
    chunk:     uint
    chunk_end: uint
    // host objects: static-header chunks
    host:      uint
    host_h:    uint
    host_end:  uint
    // the frame region
    fr_mem:    uint
    fr_box0:   uint
    fr_end:    uint
    fr_bsp:    uint
    fr_slot:   uint
    fr_saved:  uint
    fr_d:      int
    fr_spare:  int
    // files: per handle - 1, the fd (-1: closed)
    files:     Buf
    // tests
    in_test:   bool
    ctx:       [24]u64
    tout:      Buf
    capt:      Buf
    tseq0:     u64
    // instrumentation
    events:    Buf      // report.Event records
    zones:     Buf      // open zones: Zone records
    totals:    Buf      // report.Total records
    t0:        i64
    t0set:     bool
    scratch:   [32]u64
}

state :: fn() -> *State {
    a := tp()
    unsafe {
        return raw.make_ptr(State, raw.Block.{ addr = cast(rawptr, a), header = cast(rawptr, a - 16), size = size_of(State) })
    }
}

// The program info table (compiler/src/native/native.w INFO_*).
INFO_TEXT      :: 0
INFO_SITES     :: 1
INFO_NSITES    :: 2
INFO_CALLS     :: 3
INFO_NCALLS    :: 4
INFO_CODE      :: 5
INFO_FUNCS     :: 6
INFO_NFUNCS    :: 7
INFO_TNAMES    :: 8
INFO_NTNAMES   :: 9
INFO_ERRN      :: 10
INFO_ERRM      :: 11
INFO_NERRS     :: 12
INFO_CORE_ERRS :: 13
INFO_MAIN      :: 14
INFO_MAIN_SITE :: 15
INFO_TESTS     :: 16
INFO_NTESTS    :: 17
INFO_FLAGS     :: 18
INFO_TRACE     :: 19
INFO_TRACE_N   :: 20
INFO_SUMMARY   :: 21
INFO_SUMMARY_N :: 22
INFO_OK        :: 23
INFO_NOERR     :: 24
INFO_STATIC    :: 25
INFO_CODE_END  :: 26

info_at :: fn(st: *State, k: int) -> u64 { return ld64(st.info + cast(uint, 8 * k)) }

// The static text at offset off (length n) as a string.
text :: fn(st: *State, off: u64, n: u64) -> string {
    if n == 0 { return "" }
    unsafe {
        b := raw.Block.{ addr = cast(rawptr, st.text + off), header = cast(rawptr, st.static_h), size = cast(int, n) }
        return raw.make_string(b, cast(int, n))
    }
}

// ---- start-up ---------------------------------------------------------------------------------

MainFn :: fn(sys: *System) -> int

// Called by the entry stub on the runtime's stack: sp0 is the kernel's
// initial stack pointer (argc, argv..., 0, envp..., 0, auxv), base the
// lowest address of the stack mapping.
start :: fn(sp0: uint, base: uint) {
    // the state, with a static header
    m := map(size_of(State) + 16)
    if m == 0 { exit(127) }
    st32(m + 4, raw.FLAG_STATIC)
    st64(m + 8, cast(u64, size_of(State)))
    set_tp(m + 16)
    st := state()
    st.repw = buf_writer(&st.rep)
    st.msgw = buf_writer(&st.msg)
    st.outw = buf_writer(&st.out)
    st.toutw = buf_writer(&st.tout)
    // generated code checks sp against stack_lim; 1 MiB of reserve below
    // it for the trap path, 64 KiB of guard at the bottom
    _ = sys3(SYS_MPROTECT, cast(int, base), 65536, 0)
    st.stack_base = base
    st.stack_lim0 = base + 0x110000
    st.stack_lim = st.stack_lim0
    st.info = info()
    st.text = cast(uint, info_at(st, INFO_TEXT))
    st.static_h = cast(uint, info_at(st, INFO_STATIC))
    st.code = cast(uint, info_at(st, INFO_CODE))
    st.code_end = cast(uint, info_at(st, INFO_CODE_END))
    st.sites = cast(uint, info_at(st, INFO_SITES))
    st.calls = cast(uint, info_at(st, INFO_CALLS))
    st.ncalls = cast(int, info_at(st, INFO_NCALLS))
    st.testing = info_at(st, INFO_FLAGS) & 1 != 0
    st.instrument = info_at(st, INFO_FLAGS) & 2 != 0
    st.argc = cast(int, ld64(sp0))
    st.argv = sp0 + 8
    st.envp = sp0 + 8 * cast(uint, st.argc + 2)
    frame_init(st)
    if st.testing {
        code := run_tests(st)
        finish(st)
        exit(code)
    }
    sys := make_system(st, false)
    status := 0
    unsafe {
        f := raw.load(MainFn, cast(rawptr, st.info + cast(uint, 8 * INFO_MAIN)))
        status = f(sys)
    }
    st = state()
    if status < 0 || status > 255 {
        report.exit_code(rep(st), cast(i64, status))
        rep_end(st, cast(u32, info_at(st, INFO_MAIN_SITE)), 0)
    }
    finish(st)
    exit(status)
}

// Normal exit: flush stdout, write instrumentation output.
finish :: fn(st: *State) {
    flush_out(st)
    if st.instrument { instr_out(st) }
}

flush_out :: fn(st: *State) {
    if st.out.n > 0 {
        _ = write_fd(1, st.out.p, st.out.n)
        st.out.n = 0
    }
}

// Out of memory inside the runtime itself.
oom :: fn() {
    st := state()
    flush_out(st)
    m := "w: out of memory in the runtime\n"
    _ = write_fd(2, str_addr(m), len(m))
    abort()
}

// SIGABRT (default action restored first), else exit status 134.
abort :: fn() {
    st := state()
    act := cast(uint, 0)
    unsafe { act = cast(uint, raw.block_of(&st.scratch).addr) }
    mfill(act, 0, 32)
    _ = sys4(SYS_RT_SIGACTION, 6, cast(int, act), 0, 8)
    st64(act, 1 << 5)
    _ = sys4(SYS_RT_SIGPROCMASK, 1, cast(int, act), 0, 8)
    _ = sys3(SYS_TGKILL, sys1(SYS_GETPID, 0), sys1(SYS_GETTID, 0), 6)
    exit(134)
}
