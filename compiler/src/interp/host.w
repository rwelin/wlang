// interp/host.w: the host System (ir.md §7.4), w run's main and w test's
// test runner (spec §19).
//
// Every capability's `data` is an `any` with type id HOST_TID referring to
// a small host object (a u32 kind and a u32 argument) in the host
// segment; its function fields are host functions (code addresses
// HOSTBIT | k).  The host forwards to the compiler's own System.

// Host functions.
H_ALLOC  : u32 : 1
H_FREE   : u32 : 2
H_READ   : u32 : 3
H_WRITE  : u32 : 4
H_WSTR   : u32 : 5
H_OPEN   : u32 : 6
H_CLOSE  : u32 : 7
H_FREAD  : u32 : 8
H_FWRITE : u32 : 9
H_FSIZE  : u32 : 10
H_REMOVE : u32 : 11
H_LIST   : u32 : 12
H_MONO   : u32 : 13
H_WALL   : u32 : 14
H_ENV    : u32 : 15

// Host object kinds.
O_ALLOC   : u32 : 1      // argument: 1 the run allocator, 2 the leak-checking test allocator
O_STDIN   : u32 : 2
O_STDOUT  : u32 : 3      // argument: 0 the compiler's stdout, 1 its stderr, 2 the test capture
O_FS      : u32 : 4
O_CLOCK   : u32 : 5
O_PROCESS : u32 : 6

pub HostState :: struct {
    run_sys:  u64           // the System of w run
    test_sys: u64           // the System of w test
    run_stdout: u64         // the stdout writer object of w run (for #foreign puts)
    test_alloc: u32         // owner id of the test allocator
    capture:  vec.Vec(u8)   // captured test output
}

host_release :: fn(it: *Interp) { vec.free(&it.host.capture, it.a) }

// A host object; returns its address.
host_obj :: fn(it: *Interp, kind: u32, arg: u32) -> u64 {
    p := host_alloc(it, 8)
    put_u32(it, p, kind)
    put_u32(it, p + 4, arg)
    return p
}

// A capability struct of size n with data = any(obj) and function k_i at 24 + 8 i.
cap :: fn(it: *Interp, n: u64, obj: u64, fns: []u32) -> u64 {
    p := host_alloc(it, n)
    host_ref(it, p, obj)
    put_u32(it, p + 16, ir.HOST_TID)
    for i in 0..len(fns) { put_u64(it, p + 24 + 8 * cast(u64, i), SEG_CODE << 32 | HOSTBIT | cast(u64, fns[i])) }
    return p
}

// Builds a System (spec §18.2) in the host segment; returns its address.
// test: the w test System (no args, captured output, leak-checking alloc).
make_system :: fn(it: *Interp, args: []string, testing: bool) -> u64 {
    s := host_alloc(it, 136)
    // args
    if len(args) > 0 {
        arr := host_alloc(it, 24 * cast(u64, len(args)))
        for i in 0..len(args) { host_string(it, arr + 24 * cast(u64, i), sbytes(args[i])) }
        host_ref(it, s, arr)
        put_u64(it, s + 16, cast(u64, len(args)))
    }
    akind: u32 = 1
    if testing { akind = 2 }
    aobj := host_obj(it, O_ALLOC, akind)
    if testing { it.host.test_alloc = truncate(u32, aobj) }
    afns := [2]u32.{ H_ALLOC, H_FREE }
    host_ref(it, s + 24, cap(it, 48, aobj, afns[..]))     // resize stays none
    rfns := [1]u32.{ H_READ }
    host_ref(it, s + 40, cap(it, 32, host_obj(it, O_STDIN, 0), rfns[..]))
    wfns := [2]u32.{ H_WRITE, H_WSTR }
    o1: u32 = 0
    o2: u32 = 1
    if testing {
        o1 = 2
        o2 = 2
    }
    out := host_obj(it, O_STDOUT, o1)
    if !testing { it.host.run_stdout = out }
    host_ref(it, s + 56, cap(it, 40, out, wfns[..]))
    host_ref(it, s + 72, cap(it, 40, host_obj(it, O_STDOUT, o2), wfns[..]))
    ffns := [7]u32.{ H_OPEN, H_CLOSE, H_FREAD, H_FWRITE, H_FSIZE, H_REMOVE, H_LIST }
    host_ref(it, s + 88, cap(it, 80, host_obj(it, O_FS, 0), ffns[..]))
    cfns := [2]u32.{ H_MONO, H_WALL }
    host_ref(it, s + 104, cap(it, 40, host_obj(it, O_CLOCK, 0), cfns[..]))
    pfns := [1]u32.{ H_ENV }
    host_ref(it, s + 120, cap(it, 32, host_obj(it, O_PROCESS, 0), pfns[..]))
    return s
}

// ---- errors -----------------------------------------------------------------------------------

// The program's id of the compiler-side error e (a std/core error).
map_err :: fn(it: *Interp, e: Error) -> u64 {
    if e == ok { return 0 }
    k := 8      // IoFailure
    if e == core.OutOfMemory { k = 0 }
    if e == core.NotFound { k = 1 }
    if e == core.AlreadyExists { k = 2 }
    if e == core.PermissionDenied { k = 3 }
    if e == core.IsDirectory { k = 4 }
    if e == core.NotDirectory { k = 5 }
    if e == core.InvalidArgument { k = 6 }
    if e == core.InvalidUtf8 { k = 7 }
    if e == core.Unsupported { k = 9 }
    return cast(u64, it.errs[k])
}

// ---- host calls -----------------------------------------------------------------------------------

// Argument i (frame offset) of call instruction x.
arg :: fn(it: *Interp, x: XIns, i: int) -> u32 { return it.xl.items[cast(int, x.b) + 1 + i] }
dst :: fn(it: *Interp, x: XIns, i: int) -> u32 { return it.xl.items[cast(int, x.c) + 1 + i] }

// The bytes of the slice or string in register q (generation-checked when non-empty).
slice_bytes :: unsafe fn(it: *Interp, q: rawptr, e: u32) -> ([]u8, bool) {
    n := raw.load(u64, raw.offset(q, 16))
    if n == 0 { return it.scratch[..0], true }
    if !check_gen(it, q, e) { return it.scratch[..0], false }
    b, ok := view(it, raw.load(u64, q), n)
    if !ok {
        v := msg_start(it)
        ap(v, it.a, "a slice passed to the host lies outside its allocation")
        _ = raise(it, e, "invalid access")
    }
    return b, ok
}

// A compiler-side string viewing b (valid only while b is not changed).
host_str :: fn(b: []u8) -> string {
    s := ""
    unsafe { s, _ = str.view_bytes(b) }
    return s
}

// Output through writer object w.
host_out :: fn(it: *Interp, w: u64, b: []u8) -> bool {
    arg := get_u32(it, w + 4)
    err := ok
    if arg == 2 {
        apb(&it.host.capture, it.a, b)
    } else if arg == 1 {
        err = io.write(it.sys.stderr, b)
    } else {
        err = io.write(it.sys.stdout, b)
    }
    return err == ok
}

host_call :: unsafe fn(it: *Interp, k: u32, x: XIns, fp: rawptr) -> bool {
    ds := host_slot(it, x, fp)
    if !host_call0(it, k, x, fp) { return false }
    if ds >= 0 && k >= H_OPEN && k <= H_LIST { fs_detail(it, k, x, fp, ds) }
    return true
}

// spec core.fs.detail: fills the caller's std/core.FsDetail slot {op u32
// @0, path string @8, os int @32} of a failed Fs call; the interpreter has
// no OS error numbers (os 0).
fs_detail :: unsafe fn(it: *Interp, k: u32, x: XIns, fp: rawptr, ds: int) {
    ei := 1
    if k == H_CLOSE || k == H_FWRITE || k == H_REMOVE { ei = 0 }
    if r64(fp, dst(it, x, ei)) == 0 { return }
    q := raw.offset(it.vbase, ds)
    raw.fill(q, 0, 40)
    raw.store(q, k - H_OPEN)
    pa := -1
    if k == H_OPEN || k == H_REMOVE { pa = 1 }
    if k == H_LIST { pa = 2 }
    if pa > 0 { raw.copy(raw.offset(q, 8), at(fp, arg(it, x, pa)), 24) }
}

host_call0 :: unsafe fn(it: *Interp, k: u32, x: XIns, fp: rawptr) -> bool {
    obj := r64(fp, arg(it, x, 0))
    switch k {
    case H_ALLOC:
        size := bitcast(i64, r64(fp, arg(it, x, 1)))
        al := bitcast(i64, r64(fp, arg(it, x, 2)))
        d := at(fp, dst(it, x, 0))
        raw.fill(d, 0, 24)
        if al <= 0 || al > 4096 || al & (al - 1) != 0 || size < 0 {
            w64(fp, dst(it, x, 1), cast(u64, it.errs[6]))
            return true
        }
        h, p, ok := heap_alloc(it, size, al, truncate(u32, obj))
        if !ok {
            w64(fp, dst(it, x, 1), cast(u64, it.errs[0]))
            return true
        }
        if truncate(u32, obj) == it.host.test_alloc { alloc_site(it, h >> 32, x.e) }
        it.segs.items[cast(int, h >> 32)].poff = p & 0xFFFF_FFFF
        raw.store(d, p)
        raw.store(raw.offset(d, 8), h)
        raw.store(raw.offset(d, 16), bitcast(u64, size))
        w64(fp, dst(it, x, 1), 0)
    case H_FREE:
        q := at(fp, arg(it, x, 1))
        return host_free(it, truncate(u32, obj), raw.load(u64, q), raw.load(u64, raw.offset(q, 8)), x.e)
    case H_READ:
        b, ok := slice_bytes(it, at(fp, arg(it, x, 1)), x.e)
        if !ok { return false }
        n, err := io.read(it.sys.stdin, b)
        w64(fp, dst(it, x, 0), bitcast(u64, cast(i64, n)))
        w64(fp, dst(it, x, 1), map_err(it, err))
    case H_WRITE, H_WSTR:
        b, ok := slice_bytes(it, at(fp, arg(it, x, 1)), x.e)
        if !ok { return false }
        e: u64 = 0
        if !host_out(it, obj, b) { e = cast(u64, it.errs[8]) }
        w64(fp, dst(it, x, 0), e)
    case H_OPEN:
        b, ok := slice_bytes(it, at(fp, arg(it, x, 1)), x.e)
        if !ok { return false }
        mode := cast(core.OpenMode, truncate(u8, r64(fp, arg(it, x, 2))))
        f, err := it.sys.fs.open(it.sys.fs.data, host_str(b), mode)
        w64(fp, dst(it, x, 0), f.handle)
        w64(fp, dst(it, x, 1), map_err(it, err))
    case H_CLOSE:
        f := core.File.{ handle = r64(fp, arg(it, x, 1)) }
        w64(fp, dst(it, x, 0), map_err(it, it.sys.fs.close(it.sys.fs.data, f)))
    case H_FREAD:
        f := core.File.{ handle = r64(fp, arg(it, x, 1)) }
        b, ok := slice_bytes(it, at(fp, arg(it, x, 2)), x.e)
        if !ok { return false }
        n, err := it.sys.fs.read(it.sys.fs.data, f, b)
        w64(fp, dst(it, x, 0), bitcast(u64, cast(i64, n)))
        w64(fp, dst(it, x, 1), map_err(it, err))
    case H_FWRITE:
        f := core.File.{ handle = r64(fp, arg(it, x, 1)) }
        b, ok := slice_bytes(it, at(fp, arg(it, x, 2)), x.e)
        if !ok { return false }
        w64(fp, dst(it, x, 0), map_err(it, it.sys.fs.write(it.sys.fs.data, f, b)))
    case H_FSIZE:
        f := core.File.{ handle = r64(fp, arg(it, x, 1)) }
        n, err := it.sys.fs.size(it.sys.fs.data, f)
        w64(fp, dst(it, x, 0), bitcast(u64, cast(i64, n)))
        w64(fp, dst(it, x, 1), map_err(it, err))
    case H_REMOVE:
        b, ok := slice_bytes(it, at(fp, arg(it, x, 1)), x.e)
        if !ok { return false }
        w64(fp, dst(it, x, 0), map_err(it, it.sys.fs.remove(it.sys.fs.data, host_str(b))))
    case H_LIST:
        return host_list_dir(it, x, fp)
    case H_MONO:
        w64(fp, dst(it, x, 0), bitcast(u64, it.sys.clock.monotonic(it.sys.clock.data)))
    case H_WALL:
        w64(fp, dst(it, x, 0), bitcast(u64, it.sys.clock.wall(it.sys.clock.data)))
    case H_ENV:
        b, ok := slice_bytes(it, at(fp, arg(it, x, 1)), x.e)
        if !ok { return false }
        d := dst(it, x, 0)
        raw.fill(at(fp, d), 0, 24)
        if v := it.sys.process.env(it.sys.process.data, host_str(b)) {
            tmp := host_alloc(it, 24)
            host_string(it, tmp, sbytes(v))
            bs, _ := view(it, tmp, 24)
            raw.copy(at(fp, d), raw.slice_block(bs).addr, 24)
        } else {
            w64(fp, d + 16, 0xFFFF_FFFF_FFFF_FFFF)
        }
    else:
        return internal_trap(it, x, "unknown host function")
    }
    return true
}

// The allocator's free (mem.free.checks, core.alloc.runtime) of block {addr, header}.
host_free :: fn(it: *Interp, owner: u32, addr: u64, hdr: u64, e: u32) -> bool {
    s := hdr >> 32
    v := msg_start(it)
    if hdr & 0xFFFF_FFFF != 0 || s < SEG_HEAP0 || s >= cast(u64, it.segs.n) {
        flags := get_u32(it, hdr + 4)
        if flags & F_STATIC != 0 {
            ap(v, it.a, "free of static data")
        } else if flags & F_FRAME != 0 {
            ap(v, it.a, "free of a reference to a local (frame header)")
        } else {
            ap(v, it.a, "free of a block this allocator did not allocate")
        }
        return raise(it, e, "bad free")
    }
    sg := it.segs.items[cast(int, s)]
    if sg.kind == SK_FREED {
        ap(v, it.a, "double free (header generation ")
        apu(v, it.a, cast(u64, get_u32(it, hdr)))
        ap(v, it.a, " is no longer live)")
        return raise(it, e, "bad free")
    }
    if sg.kind != SK_HEAP || sg.owner != owner {
        ap(v, it.a, "free of a block this allocator did not allocate")
        return raise(it, e, "bad free")
    }
    if addr != (s << 32 | sg.poff) {
        ap(v, it.a, "free of a reference that is not the start of its allocation")
        return raise(it, e, "bad free")
    }
    heap_free(it, s)
    return true
}

// Records the allocation site of heap segment s: the current call site of
// the innermost frame that is not in a std module (e: the host call's site).
alloc_site :: fn(it: *Interp, s: u64, e: u32) {
    k := it.frames.n - 1
    site := e
    while k >= 0 {
        fr := it.frames.items[k]
        if it.m.funcs.items[cast(int, fr.f)].flags & ir.IRF_STD == 0 { break }
        if fr.call_pc < 0 { break }
        site = it.code.items[fr.call_pc].e
        k -= 1
    }
    it.segs.items[cast(int, s)].site = site
}

// fs.list_dir(data, a, path): the names, allocated with the program's allocator a.
host_list_dir :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> bool {
    aq := at(fp, arg(it, x, 1))
    b, okb := slice_bytes(it, at(fp, arg(it, x, 2)), x.e)
    if !okb { return false }
    d := dst(it, x, 0)
    de := dst(it, x, 1)
    raw.fill(at(fp, d), 0, 24)
    names, err := it.sys.fs.list_dir(it.sys.fs.data, it.sys.alloc, host_str(b))
    if err != ok {
        w64(fp, de, map_err(it, err))
        return true
    }
    defer free_names(it, names)
    aref: [16]u8
    for i in 0..16 { aref[i] = raw.load(u8, raw.offset(aq, i)) }
    n := len(names)
    arr, ah, aok, st := call_alloc(it, aref[..], cast(i64, 24 * n), 8, x)
    if !st { return false }
    if !aok {
        w64(fp, de, cast(u64, it.errs[0]))
        return true
    }
    for i in 0..n {
        nb := sbytes(names[i])
        p, h, ok2, st2 := call_alloc(it, aref[..], cast(i64, len(nb)), 1, x)
        if !st2 { return false }
        if !ok2 {
            w64(fp, de, cast(u64, it.errs[0]))
            return true
        }
        bs, _ := view(it, p, cast(u64, len(nb)))
        for j in 0..len(nb) { bs[j] = nb[j] }
        at2 := arr + 24 * cast(u64, i)
        put_ref(it, at2, p, get_u32(it, h), p - h)
        put_u64(it, at2 + 16, cast(u64, len(nb)))
    }
    fpp := frame_ptr(it)
    q := at(fpp, d)
    raw.store(q, arr)
    raw.store(raw.offset(q, 8), get_u32(it, ah))
    raw.store(raw.offset(q, 12), truncate(u32, arr - ah))
    raw.store(raw.offset(q, 16), cast(u64, n))
    w64(fpp, de, 0)
    return true
}

free_names :: fn(it: *Interp, names: []string) {
    for s in names { str.free(it.sys.alloc, s) }
    if len(names) > 0 { vec.free_slice(it.sys.alloc, names) }
}

// Calls allocator *aref's alloc(data, size, align): (addr, header, ok,
// status), status false after a trap.
call_alloc :: unsafe fn(it: *Interp, aref: []u8, size: i64, al: i64, x: XIns) -> (u64, u64, bool, bool) {
    sz := size
    if sz == 0 { sz = 1 }
    tmp: [24]u8
    for i in 0..16 { tmp[i] = aref[i] }
    q := raw.slice_block(tmp[..]).addr
    if !check_gen(it, q, x.e) { return 0, 0, false, false }
    ab, ok := view(it, raw.load(u64, q), 40)
    if !ok { return 0, 0, false, false }
    fv := get_le(ab, 24, 8)
    obj := get_le(ab, 0, 8)
    if fv == SEG_CODE << 32 | HOSTBIT | cast(u64, H_ALLOC) {
        h, p, ok2 := heap_alloc(it, sz, al, truncate(u32, obj))
        if !ok2 { return 0, 0, false, true }
        it.segs.items[cast(int, h >> 32)].poff = p & 0xFFFF_FFFF
        if truncate(u32, obj) == it.host.test_alloc { alloc_site(it, h >> 32, x.e) }
        return p, h, true, true
    }
    if fv >> 32 != SEG_CODE || fv & HOSTBIT != 0 { return 0, 0, false, true }
    args: [40]u8
    for i in 0..24 { args[i] = ab[i] }
    put_le(args[..], 24, bitcast(u64, sz), 8)
    put_le(args[..], 32, bitcast(u64, al), 8)
    st := call_func(it, truncate(u32, fv), args[..])
    if st != .ok { return 0, 0, false, false }
    r := result(it)
    if len(r) < 32 || get_le(r, 24, 8) != 0 { return 0, 0, false, true }
    return get_le(r, 0, 8), get_le(r, 8, 8), true, true
}

// ---- w run and w test ----------------------------------------------------------------------------

// Runs main (IR function f) with program arguments args: (status, ok);
// ok false after a trap (the report is in it.report).  exit_site: the
// exit-code site (entry.main.run).
pub run_main :: fn(it: *Interp, f: u32, args: []string, exit_site: u32) -> (int, bool) {
    if it.host.run_sys == 0 { it.host.run_sys = make_system(it, args, false) }
    a: [16]u8
    put_ref_bytes(a[..], it.host.run_sys)
    st := call_func(it, f, a[..])
    if st != .ok { return 134, false }
    v := bitcast(i64, get_le(result(it), 0, 8))
    if v < 0 || v > 255 {
        _ = exit_code_trap(it, exit_site, v)
        return 134, false
    }
    return cast(int, v), true
}

put_ref_bytes :: fn(b: []u8, addr: u64) {
    put_le(b, 0, addr, 8)
    put_le(b, 8, 0, 4)
    put_le(b, 12, addr & 0xFFFF_FFFF, 4)
}

// One leaked allocation.
Leak :: struct {
    seq:  u64
    seg:  u64
}

// Runs test function f; returns whether it passed.  The result lines
// (trap report, leak report, captured output) are appended to out.
pub run_test :: fn(it: *Interp, f: u32, out: *vec.Vec(u8)) -> bool {
    if it.host.test_sys == 0 { it.host.test_sys = make_system(it, []string.{}, true) }
    it.host.capture.n = 0
    seq0 := it.alloc_seq
    nparams := it.m.funcs.items[cast(int, f)].nparams
    a: [16]u8
    put_ref_bytes(a[..], it.host.test_sys)
    st: Status = .ok
    if nparams == 1 { st = call_func(it, f, a[..]) } else { st = call_func(it, f, a[..0]) }
    pass := true
    if st != .ok {
        pass = false
        if st == .unsupported {
            ap(out, it.a, "trap: unsupported: the interpreter cannot run this test\n")
        } else {
            apb(out, it.a, trap_report(it))
        }
        reset(it)
    }
    // leaks (only when the test returned)
    if pass {
        leaks: vec.Vec(Leak)
        defer vec.free(&leaks, it.a)
        for s in cast(int, SEG_HEAP0)..it.segs.n {
            sg := it.segs.items[s]
            if sg.kind == SK_HEAP && sg.owner == it.host.test_alloc && sg.seq >= seq0 {
                vec.push(&leaks, it.a, Leak.{ seq = sg.seq, seg = cast(u64, s) })
            }
        }
        if leaks.n > 0 {
            pass = false
            sort_leaks(vec.view(&leaks))
            ap(out, it.a, "leak: ")
            apu(out, it.a, cast(u64, leaks.n))
            if leaks.n == 1 { ap(out, it.a, " allocation was not freed\n") } else { ap(out, it.a, " allocations were not freed\n") }
            for lk in vec.view(&leaks) {
                sg := it.segs.items[cast(int, lk.seg)]
                ap(out, it.a, "  ")
                api(out, it.a, sg.req)
                ap(out, it.a, " bytes allocated at ")
                s := it.m.sites.items[cast(int, sg.site)]
                if sg.site != 0 && s.file >= 0 {
                    site_loc(it, out, s)
                    ap(out, it.a, " in ")
                    ap(out, it.a, it.m.funcs.items[cast(int, s.func)].name)
                } else {
                    ap(out, it.a, "?")
                }
                vec.push(out, it.a, '\n')
                heap_free(it, lk.seg)
            }
        }
    }
    if !pass && it.host.capture.n > 0 {
        ap(out, it.a, "--- output\n")
        apb(out, it.a, vec.view(&it.host.capture))
        if it.host.capture.items[it.host.capture.n - 1] != '\n' { vec.push(out, it.a, '\n') }
        ap(out, it.a, "---\n")
    }
    return pass
}

sort_leaks :: fn(xs: []Leak) {
    for i in 1..len(xs) {
        k := xs[i]
        j := i - 1
        while j >= 0 && xs[j].seq > k.seq {
            xs[j + 1] = xs[j]
            j -= 1
        }
        xs[j + 1] = k
    }
}
