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
H_STAT   : u32 : 16
H_MKDIR  : u32 : 17
H_RENAME : u32 : 18
H_SLEEP  : u32 : 19
H_SPAWN  : u32 : 20
H_WAIT   : u32 : 21
H_RANDOM : u32 : 22

// Host object kinds.
O_ALLOC   : u32 : 1      // argument: 1 the run allocator, 2 the leak-checking test allocator
O_STDIN   : u32 : 2
O_STDOUT  : u32 : 3      // argument: 0 the compiler's stdout, 1 its stderr, 2 the test capture
O_FS      : u32 : 4
O_CLOCK   : u32 : 5
O_PROCESS : u32 : 6
O_RANDOM  : u32 : 7      // argument: 0 the compiler's random, 1 the test System's fixed sequence

pub HostState :: struct {
    run_sys:  u64           // the System of w run
    test_sys: u64           // the System of w test
    run_stdout: u64         // the stdout writer object of w run (for #foreign puts)
    test_alloc: u32         // owner id of the test allocator
    ct_alloc: u64           // the allocator of lint runs (std/lint)
    capture:  vec.Vec(u8)   // captured test output
    rnd:      u64           // the test System's random: splitmix64 state, 0 at each test
    rnd_word: u64
    fs:       u64           // the program's Fs capability (make_system), put in a Child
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
    s := host_alloc(it, 152)
    // args
    if len(args) > 0 {
        arr := host_alloc(it, 24 * cast(u64, len(args)))
        for i in 0..len(args) { host_string(it, arr + 24 * cast(u64, i), ir.sbytes(args[i])) }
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
    ffns := [10]u32.{ H_OPEN, H_CLOSE, H_FREAD, H_FWRITE, H_FSIZE, H_REMOVE, H_LIST, H_STAT, H_MKDIR, H_RENAME }
    it.host.fs = cap(it, 104, host_obj(it, O_FS, 0), ffns[..])
    host_ref(it, s + 88, it.host.fs)
    cfns := [3]u32.{ H_MONO, H_WALL, H_SLEEP }
    host_ref(it, s + 104, cap(it, 48, host_obj(it, O_CLOCK, 0), cfns[..]))
    pfns := [3]u32.{ H_ENV, H_SPAWN, H_WAIT }
    host_ref(it, s + 120, cap(it, 48, host_obj(it, O_PROCESS, 0), pfns[..]))
    r: u32 = 0
    if testing { r = 1 }
    gfns := [1]u32.{ H_RANDOM }
    host_ref(it, s + 136, cap(it, 32, host_obj(it, O_RANDOM, r), gfns[..]))
    return s
}

// ---- errors -----------------------------------------------------------------------------------

// The program's id of the compiler-side error e: the error of the same
// canonical name (err.name.builtin; the host's errors are std/core's).
map_err :: fn(it: *Interp, e: Error) -> u64 {
    if e == ok { return 0 }
    name := error_name(e)
    for i in 1..it.m.err_name.n {
        sp := it.m.err_name.items[i]
        if bstr(ir.data_bytes(it.m, sp.off, sp.len)) == name { return cast(u64, i) }
    }
    return 0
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
        w := rep_kind(it, "invalid access")
        report.put(&w, "a slice passed to the host lies outside its allocation")
        _ = raise(it, e)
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
        vec.push_bytes(&it.host.capture, it.a, b)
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
    if ds >= 0 { put_detail(it, k, x, fp, ds) }
    // a failing capability call (its Error result nonzero) traces; a
    // received detail is the last result, after the Error (prep DFWD)
    nd := cast(int, it.xl.items[cast(int, x.c)])
    if x.f != 0 && x.f != DFWD { nd -= 1 }
    if nd > 0 {
        code := truncate(u32, r64(fp, dst(it, x, nd - 1)))
        if code != 0 { host_trace(it, k, code) }
    }
    return true
}

// spec core.fs.detail, core.proc.detail: fills the caller's detail slot (a
// std/core.FsDetail or ProcDetail: {op u32 @0, path string @8, os int @32})
// of a failed Fs or Process call; the interpreter has no OS error numbers
// (os 0).  The path is the call's path argument (the Command's first field
// for spawn).
put_detail :: unsafe fn(it: *Interp, k: u32, x: XIns, fp: rawptr, ds: int) {
    op: u32 = 0
    ei := 1     // the result index of the error
    pa := -1    // the argument index of the path
    if k >= H_OPEN && k <= H_LIST {
        op = k - H_OPEN
        if k == H_CLOSE || k == H_FWRITE || k == H_REMOVE { ei = 0 }
        if k == H_OPEN || k == H_REMOVE { pa = 1 }
        if k == H_LIST { pa = 2 }
    } else if k >= H_STAT && k <= H_RENAME {
        op = k - H_STAT + 7
        if k != H_STAT { ei = 0 }
        pa = 1
    } else if k == H_SPAWN {
        pa = 1
    } else if k == H_WAIT {
        op = 1
    } else {
        return
    }
    if r64(fp, dst(it, x, ei)) == 0 { return }
    q := raw.offset(it.vbase, ds)
    raw.fill(q, 0, 40)
    raw.store(q, op)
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
            w64(fp, dst(it, x, 1), map_err(it, core.InvalidArgument))
            return true
        }
        h, p, ok := heap_alloc(it, size, al, truncate(u32, obj))
        if !ok {
            w64(fp, dst(it, x, 1), map_err(it, core.OutOfMemory))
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
        if !host_out(it, obj, b) { e = map_err(it, core.IoFailure) }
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
            host_string(it, tmp, ir.sbytes(v))
            bs, _ := view(it, tmp, 24)
            raw.copy(at(fp, d), raw.slice_block(bs).addr, 24)
        } else {
            w64(fp, d + 16, 0xFFFF_FFFF_FFFF_FFFF)
        }
    case H_STAT:
        b, ok := slice_bytes(it, at(fp, arg(it, x, 1)), x.e)
        if !ok { return false }
        d := at(fp, dst(it, x, 0))
        raw.fill(d, 0, 24)
        err: Error = core.Unsupported
        if f := it.sys.fs.stat {
            fi := core.FileInfo.{}
            fi, err = f(it.sys.fs.data, host_str(b))
            raw.store(d, cast(u32, fi.kind))
            raw.store(raw.offset(d, 8), fi.size)
            raw.store(raw.offset(d, 16), fi.mtime_ns)
        }
        w64(fp, dst(it, x, 1), map_err(it, err))
    case H_MKDIR:
        b, ok := slice_bytes(it, at(fp, arg(it, x, 1)), x.e)
        if !ok { return false }
        err: Error = core.Unsupported
        if f := it.sys.fs.mkdir { err = f(it.sys.fs.data, host_str(b)) }
        w64(fp, dst(it, x, 0), map_err(it, err))
    case H_RENAME:
        b, ok := slice_bytes(it, at(fp, arg(it, x, 1)), x.e)
        if !ok { return false }
        b2, ok2 := slice_bytes(it, at(fp, arg(it, x, 2)), x.e)
        if !ok2 { return false }
        err: Error = core.Unsupported
        if f := it.sys.fs.rename { err = f(it.sys.fs.data, host_str(b), host_str(b2)) }
        w64(fp, dst(it, x, 0), map_err(it, err))
    case H_SLEEP:
        ns := bitcast(i64, r64(fp, arg(it, x, 1)))
        c := it.sys.clock
        if f := c.sleep {
            if ns > 0 { f(c.data, ns) }
        } else {
            // a compiler whose own clock cannot sleep waits on its monotonic clock
            t0 := c.monotonic(c.data)
            while c.monotonic(c.data) - t0 < ns { }
        }
    case H_RANDOM:
        b, good := slice_bytes(it, at(fp, arg(it, x, 1)), x.e)
        if !good { return false }
        err := ok
        if get_u32(it, obj + 4) == 1 {
            for i in 0..len(b) {
                if i % 8 == 0 { it.host.rnd_word = splitmix(&it.host.rnd) }
                b[i] = truncate(u8, it.host.rnd_word >> cast(u64, 8 * (i % 8)))
            }
        } else {
            err = it.sys.random.fill(it.sys.random.data, b)
        }
        w64(fp, dst(it, x, 0), map_err(it, err))
    case H_SPAWN:
        return host_spawn(it, x, fp)
    case H_WAIT:
        q := at(fp, arg(it, x, 1))
        c := core.Child.{ pid = bitcast(i64, raw.load(u64, q)), fs = it.sys.fs }
        d := at(fp, dst(it, x, 0))
        raw.fill(d, 0, 16)
        err: Error = core.Unsupported
        if f := it.sys.process.wait {
            st := core.ExitStatus.{}
            st, err = f(it.sys.process.data, c)
            raw.store(d, st.code)
            raw.store(raw.offset(d, 8), st.signal)
        }
        w64(fp, dst(it, x, 1), map_err(it, err))
    else:
        return internal_trap(it, x, "unknown host function")
    }
    return true
}

// The next number of splitmix64 with state x (as std/rt's test System;
// twins: std/rt/sys.w and std/random).
splitmix :: fn(x: *u64) -> u64 {
    x.* +%= 0x9E37_79B9_7F4A_7C15
    z := x.*
    z = (z ^ (z >> 30)) *% 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) *% 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
}

// process.spawn(data, cmd): the Command (std/core layout: path @0, args
// @24, env @48 (?[]string, none: length all ones), dir @72, stdin @96,
// stdout @100, stderr @104) read as compiler-side views; the Child's pipes
// are files of the compiler's Fs, which the program's Fs forwards to (its
// layout: pid @0, fs @8, stdin @24, stdout @32, stderr @40).
host_spawn :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> bool {
    q := at(fp, arg(it, x, 1))
    d := at(fp, dst(it, x, 0))
    raw.fill(d, 0, 48)
    cmd := core.Command.{}
    pb, ok := slice_bytes(it, q, x.e)
    if !ok { return false }
    cmd.path = host_str(pb)
    args: vec.Vec(string)
    defer vec.free(&args, it.a)
    if !host_strings(it, raw.offset(q, 24), &args, x.e) { return false }
    cmd.args = vec.view(&args)
    env: vec.Vec(string)
    defer vec.free(&env, it.a)
    if raw.load(u64, raw.offset(q, 64)) != 0xFFFF_FFFF_FFFF_FFFF {
        if !host_strings(it, raw.offset(q, 48), &env, x.e) { return false }
        cmd.env = vec.view(&env)
    }
    db, ok2 := slice_bytes(it, raw.offset(q, 72), x.e)
    if !ok2 { return false }
    cmd.dir = host_str(db)
    cmd.stdin = cast(core.Stdio, truncate(u8, raw.load(u32, raw.offset(q, 96))))
    cmd.stdout = cast(core.Stdio, truncate(u8, raw.load(u32, raw.offset(q, 100))))
    cmd.stderr = cast(core.Stdio, truncate(u8, raw.load(u32, raw.offset(q, 104))))
    err: Error = core.Unsupported
    if f := it.sys.process.spawn {
        c, e := f(it.sys.process.data, cmd)
        err = e
        raw.store(d, c.pid)
        // a reference to the host object it.host.fs (as put_ref_bytes)
        raw.store(raw.offset(d, 8), it.host.fs)
        raw.store(raw.offset(d, 20), truncate(u32, it.host.fs))
        raw.store(raw.offset(d, 24), c.stdin.handle)
        raw.store(raw.offset(d, 32), c.stdout.handle)
        raw.store(raw.offset(d, 40), c.stderr.handle)
    }
    w64(fp, dst(it, x, 1), map_err(it, err))
    return true
}

// Appends views of the strings of the []string at q (a slice value in the
// host's reach) to out; false after a trap.
host_strings :: unsafe fn(it: *Interp, q: rawptr, out: *vec.Vec(string), e: u32) -> bool {
    n := raw.load(u64, raw.offset(q, 16))
    if n == 0 { return true }
    if !check_gen(it, q, e) { return false }
    arr, ok := view(it, raw.load(u64, q), 24 * n)
    if !ok { return false }
    base := raw.slice_block(arr).addr
    for i in 0..cast(int, n) {
        b, ok2 := slice_bytes(it, raw.offset(base, 24 * i), e)
        if !ok2 { return false }
        vec.push(out, it.a, host_str(b))
    }
    return true
}

// The allocator's free (mem.free.checks, core.alloc.runtime) of block {addr, header}.
host_free :: fn(it: *Interp, owner: u32, addr: u64, hdr: u64, e: u32) -> bool {
    s := hdr >> 32
    why := report.BadFree.foreign
    gen: u32 = 0
    if hdr & 0xFFFF_FFFF != 0 || s < SEG_HEAP0 || s >= cast(u64, it.segs.n) {
        flags := get_u32(it, hdr + 4)
        if flags & F_STATIC != 0 {
            why = .static_data
        } else if flags & F_FRAME != 0 {
            why = .local
        }
    } else {
        sg := it.segs.items[cast(int, s)]
        if sg.kind == SK_FREED {
            why = .double
            gen = get_u32(it, hdr)
        } else if sg.kind == SK_HEAP && sg.owner == owner {
            if addr == (s << 32 | sg.poff) {
                heap_free(it, s)
                return true
            }
            why = .interior
        }
    }
    w := rep(it)
    report.bad_free(&w, why, gen)
    return raise(it, e)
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
        w64(fp, de, map_err(it, core.OutOfMemory))
        return true
    }
    for i in 0..n {
        nb := ir.sbytes(names[i])
        p, h, ok2, st2 := call_alloc(it, aref[..], cast(i64, len(nb)), 1, x)
        if !st2 { return false }
        if !ok2 {
            // free the names copied so far and the array (TD-S18's rt_list)
            for j in 0..i {
                q := arr + 24 * cast(u64, j)
                pj := get_u64(it, q)
                nj := bitcast(i64, get_u64(it, q + 16))
                if !call_free(it, aref[..], pj, pj - cast(u64, get_u32(it, q + 12)), nj, x) { return false }
            }
            if !call_free(it, aref[..], arr, ah, cast(i64, 24 * n), x) { return false }
            w64(fp, de, map_err(it, core.OutOfMemory))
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

// Calls allocator *aref's free(data, block) on the block at p with header
// h and size n (as call_alloc returned and was given them); false after a
// trap.
call_free :: unsafe fn(it: *Interp, aref: []u8, p: u64, h: u64, n: i64, x: XIns) -> bool {
    tmp: [24]u8
    for i in 0..16 { tmp[i] = aref[i] }
    q := raw.slice_block(tmp[..]).addr
    if !check_gen(it, q, x.e) { return false }
    ab, ok := view(it, raw.load(u64, q), 40)
    if !ok { return false }
    fv := get_le(ab, 32, 8)
    if fv == SEG_CODE << 32 | HOSTBIT | cast(u64, H_FREE) { return host_free(it, truncate(u32, get_le(ab, 0, 8)), p, h, x.e) }
    if fv >> 32 != SEG_CODE || fv & HOSTBIT != 0 { return true }
    args: [48]u8
    for i in 0..24 { args[i] = ab[i] }
    put_le(args[..], 24, p, 8)
    put_le(args[..], 32, h, 8)
    put_le(args[..], 40, bitcast(u64, n), 8)
    return call_func(it, truncate(u32, fv), args[..]) == .ok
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
// (trap report, leak report, captured output) are written to w.
pub run_test :: fn(it: *Interp, f: u32, w: *core.Writer) -> bool {
    if it.host.test_sys == 0 { it.host.test_sys = make_system(it, []string.{}, true) }
    it.host.capture.n = 0
    it.host.rnd = 0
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
            report.head(w, "unsupported")
            report.put(w, "the interpreter cannot run this test\n")
        } else {
            report.put_bytes(w, trap_report(it))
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
            sort.sort(vec.view(&leaks), fn(x: Leak, y: Leak) -> bool { return x.seq < y.seq })
            report.leaks(w, leaks.n)
            for lk in vec.view(&leaks) {
                sg := it.segs.items[cast(int, lk.seg)]
                loc := site_text(it, sg.site)
                func := ""
                if len(loc) > 0 { func = it.m.funcs.items[cast(int, it.m.sites.items[cast(int, sg.site)].func)].name }
                report.leak(w, cast(u64, sg.req), loc, func)
                free_text(it, loc)
                heap_free(it, lk.seg)
            }
        }
    }
    if !pass { report.test_output(w, vec.view(&it.host.capture)) }
    return pass
}
