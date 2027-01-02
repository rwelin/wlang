// std/rt — the runtime of the compiled targets: linux-aarch64
// (docs/native-aarch64.md) and c (compiler/README.md, the C target).
//
// Internal: not part of the std API (spec §18).  The code generators
// compile this module with every program and call its entry points
// (compiler/src/backend backend.RT_NAMES) directly; the functions below
// marked "intrinsic" have placeholder bodies, and their calls are the
// platform intrinsics of the IR (ir.Intrin tp … info).
//
// There are no module variables in W: the runtime's state is one `State`
// in memory obtained from the platform, whose address is the thread
// pointer (`tp()`: TPIDR_EL0, or a global of the C shim); it carries a
// static header (generation 0), so ordinary checked references reach it.
// Its first field is the stack limit the native code compares the stack
// pointer with.
//
// Everything that differs between the targets is in os.w, the platform
// layer: Linux system calls on linux-aarch64, the functions of the C
// shim (std/rt/c/body.c, #foreign) on c.  The rest is portable.
//
// Files: rt.w (state, program info, start-up and exit), os.w (the
// platform layer), trap.w (reports and the panic path), heap.w (the
// runtime allocator), frame.w (the frame region), sys.w (the System),
// test.w (the test runner), instr.w (instrumentation), buf.w (byte
// buffers), etrace.w (the error trace).  The text of every report is written by std/rt/report, which
// the interpreter shares.
core   :: import "std/core"
raw    :: import "std/raw"
report :: import "std/rt/report"
value  :: import "std/rt/value"

// ---- intrinsics ---------------------------------------------------------------------------

// The thread pointer: the State's address.
#tag raw.supplied
tp :: fn() -> uint { return 0 }
#tag raw.supplied
set_tp :: fn(p: uint) { }
// The frame pointer (x29) of the calling function (linux-aarch64; 0 on c).
#tag raw.supplied
fp :: fn() -> uint { return 0 }
// Saves the callee-saved registers, sp, fp and a resume address in
// buf[0..168); returns 0, or v when ctx_restore(buf, v) resumes it
// (linux-aarch64 only: on c the shim's setjmp, os.w run_test).
#tag raw.supplied
ctx_save :: fn(buf: uint) -> int { return 0 }
#tag raw.supplied
ctx_restore :: fn(buf: uint, v: int) { }
// The address of the program info table.
#tag raw.supplied
info :: fn() -> uint { return 0 }

// ---- the error trace ------------------------------------------------------------------------

// The tag of a function of the runtime that returns an Error and is pub
// or used as a value (report.Implements, spec err.trace.runtime).
implements :: report.implements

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
    ctx:       [24]u64  // linux: the runner's context (ctx_save)
    tsys:      *System  // c: the System of the tests (os.w run_test)
    fs:        *core.Fs // the Fs of make_system, which rt_spawn puts in a Child
    tout:      Buf
    capt:      Buf
    tseq0:     u64
    rnd:       u64      // the test System's random (sys.w rt_random)
    rnd_word:  u64
    // instrumentation
    events:    Buf      // report.Event records
    zones:     Buf      // open zones: Zone records
    totals:    Buf      // Total records
    t0:        i64
    t0set:     bool
    scratch:   [32]u64
    out_errno: int      // the errno of the first failed write to stdout (0: none)
    // the error trace (etrace.w): the current thread's block, the main
    // thread's and the tests'
    trace:     uint
    tb:        [34]u64
}

state :: fn() -> *State {
    a := tp()
    unsafe {
        return raw.make_ptr(State, raw.Block.{ addr = cast(rawptr, a), header = cast(rawptr, a - 16), size = size_of(State) })
    }
}

// The program info table (compiler/src/backend backend.INFO_*).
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
INFO_MAIN      :: 13
INFO_MAIN_SITE :: 14
INFO_TESTS     :: 15
INFO_NTESTS    :: 16
// 17: unused (it held build flags, which are now build options)
INFO_TRACE     :: 18
INFO_TRACE_N   :: 19
INFO_SUMMARY   :: 20
INFO_SUMMARY_N :: 21
INFO_OK        :: 22
INFO_NOERR     :: 23
INFO_STATIC    :: 24
INFO_CODE_END  :: 25
INFO_KEYS      :: 26
INFO_NKEYS     :: 27

// Is the build instrumented (spec §23)?  Only then is the instrumentation
// output part of the program.
INSTRUMENT :: build_option("instrument") != "off"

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

// The entry point of a program.  linux-aarch64: called by the entry stub
// on the runtime's stack, a the kernel's initial stack pointer (argc,
// argv..., 0, envp..., 0, auxv) and b the lowest address of the stack
// mapping; c: called by the shim's main with argc and argv.
start :: fn(a: uint, b: uint) {
    st := init(a, b)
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
    exit(finish(st, status))
}

// The entry point of a test build (`--test`): start runs the tests.
start_tests :: fn(a: uint, b: uint) {
    st := init(a, b)
    code := run_tests(st)
    exit(finish(st, code))
}

// The state (with a static header), the program info, the platform's
// part (os.w platform_init) and the frame region.
init :: fn(a: uint, b: uint) -> *State {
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
    platform_init(st, a, b)
    st.info = info()
    st.text = cast(uint, info_at(st, INFO_TEXT))
    st.static_h = cast(uint, info_at(st, INFO_STATIC))
    st.code = cast(uint, info_at(st, INFO_CODE))
    st.code_end = cast(uint, info_at(st, INFO_CODE_END))
    st.sites = cast(uint, info_at(st, INFO_SITES))
    st.calls = cast(uint, info_at(st, INFO_CALLS))
    st.ncalls = cast(int, info_at(st, INFO_NCALLS))
    frame_init(st)
    trace_reset(st)
    return st
}

// Normal exit (entry.main.exit_flush): flush stdout, write
// instrumentation output, and report a failed write to stdout as gnulib's
// close_stdout does: "PROGRAM: write error: REASON" on stderr, and status 1
// instead of 0. Returns the exit status.
finish :: fn(st: *State, status: int) -> int {
    flush_out(st)
    if INSTRUMENT { instr_out(st) }
    if st.out_errno == 0 { return status }
    m: Buf
    defer buf_free(&m)
    if st.argc > 0 {
        a := cast(uint, ld64(st.argv))
        buf_put(&m, a, cstr_len(a))
    } else {
        buf_str(&m, "w")
    }
    buf_str(&m, ": write error: ")
    errno_text(&m, st.out_errno)
    buf_byte(&m, '\n')
    _ = write_fd(2, m.p, m.n)
    if status == 0 { return 1 }
    return status
}

// The reason of a write error, as strerror gives it for the usual ones.
errno_text :: fn(m: *Buf, e: int) {
    switch e {
    case 5:   buf_str(m, "Input/output error")
    case 9:   buf_str(m, "Bad file descriptor")
    case 27:  buf_str(m, "File too large")
    case 28:  buf_str(m, "No space left on device")
    case 32:  buf_str(m, "Broken pipe")
    case 122: buf_str(m, "Disk quota exceeded")
    else:
        buf_str(m, "error ")
        d: [20]u8
        k := 20
        v := e
        while true {
            k -= 1
            d[k] = cast(u8, '0' + v % 10)
            v /= 10
            if v == 0 { break }
        }
        buf_bytes(m, d[k..])
    }
}

// Writes the stdout buffer; the first failure is kept for finish.
flush_out :: fn(st: *State) {
    if st.out.n > 0 {
        note_out(st, write_fd_errno(1, st.out.p, st.out.n))
        st.out.n = 0
    }
}

// Records e (an errno of a write to stdout, 0: none) for finish.
note_out :: fn(st: *State, e: int) {
    if e != 0 && st.out_errno == 0 { st.out_errno = e }
}

// Out of memory inside the runtime itself.
oom :: fn() {
    st := state()
    flush_out(st)
    m := "w: out of memory in the runtime\n"
    _ = write_fd(2, str_addr(m), len(m))
    abort()
}
