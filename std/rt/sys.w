// std/rt/sys.w: the System (spec §18.2) and its capabilities, on Linux
// system calls.  Host objects (the System, the capability structs, their
// data, argument and environment strings) live in chunks with a static
// header (generation 0), as in the C runtime.

HOST_ALLOC   : u32 : 1
HOST_STDIN   : u32 : 2
HOST_OUT     : u32 : 3
HOST_FS      : u32 : 4
HOST_CLOCK   : u32 : 5
HOST_PROCESS : u32 : 6

// n bytes of zeroed host memory (8-aligned) and its header.
host_alloc :: fn(st: *State, n: int) -> (uint, uint) {
    k := round(n, 16)
    if st.host == 0 || cast(int, st.host_end - st.host) < k {
        cap := 65536
        if k > cap - 16 { cap = round(k + 16, 65536) }
        p := map(cap)
        if p == 0 { oom() }
        hset(p, 0, raw.FLAG_STATIC, cast(u64, cap - 16))
        st.host = p + 16
        st.host_h = p
        st.host_end = p + cast(uint, cap)
    }
    p := st.host
    st.host += cast(uint, k)
    return p, st.host_h
}

host_new :: fn(st: *State, $T: type) -> *T {
    p, h := host_alloc(st, size_of(T))
    unsafe { return raw.make_ptr(T, raw.Block.{ addr = cast(rawptr, p), header = cast(rawptr, h), size = size_of(T) }) }
}

host_string :: fn(st: *State, src: uint, n: int) -> string {
    if n == 0 { return "" }
    p, h := host_alloc(st, n)
    mcopy(p, src, n)
    unsafe { return raw.make_string(raw.Block.{ addr = cast(rawptr, p), header = cast(rawptr, h), size = n }, n) }
}

host_obj :: fn(st: *State, kind: u32, arg: u32) -> any {
    o := host_new(st, Host)
    o.kind = kind
    o.arg = arg
    return to_any(o)
}

make_system :: fn(st: *State, testing: bool) -> *System {
    s := host_new(st, System)
    if !testing && st.argc > 0 {
        p, h := host_alloc(st, 24 * st.argc)
        args: []string
        unsafe { args = raw.make_slice(string, raw.Block.{ addr = cast(rawptr, p), header = cast(rawptr, h), size = 24 * st.argc }, st.argc) }
        for i in 0..st.argc {
            a := cast(uint, ld64(st.argv + cast(uint, 8 * i)))
            args[i] = host_string(st, a, cstr_len(a))
        }
        s.args = args
    }
    t: u32 = 0
    if testing { t = 2 }
    al := host_new(st, Allocator)
    a1: u32 = 1
    if testing { a1 = 2 }
    al.data = host_obj(st, HOST_ALLOC, a1)
    al.alloc = rt_alloc
    al.free = rt_free
    s.alloc = al
    rd := host_new(st, core.Reader)
    rd.data = host_obj(st, HOST_STDIN, 0)
    rd.read = rt_read
    s.stdin = rd
    wo := host_new(st, core.Writer)
    wo.data = host_obj(st, HOST_OUT, t)
    wo.write = rt_write
    wo.write_str = rt_write_str
    s.stdout = wo
    we := host_new(st, core.Writer)
    e: u32 = 1
    if testing { e = 2 }
    we.data = host_obj(st, HOST_OUT, e)
    we.write = rt_write
    we.write_str = rt_write_str
    s.stderr = we
    f := host_new(st, core.Fs)
    f.data = host_obj(st, HOST_FS, 0)
    f.open = rt_open
    f.close = rt_close
    f.read = rt_fread
    f.write = rt_fwrite
    f.size = rt_fsize
    f.remove = rt_remove
    f.list_dir = rt_list
    s.fs = f
    c := host_new(st, core.Clock)
    c.data = host_obj(st, HOST_CLOCK, 0)
    c.monotonic = rt_mono
    c.wall = rt_wall
    s.clock = c
    pr := host_new(st, core.Process)
    pr.data = host_obj(st, HOST_PROCESS, 0)
    pr.env = rt_env
    s.process = pr
    return s
}

cstr_len :: fn(p: uint) -> int {
    n := 0
    while ld8(p + cast(uint, n)) != 0 { n += 1 }
    return n
}

// errno -> Error (as the C runtime).
errno_err :: fn(e: int) -> Error {
    switch e {
    case 2: return core.NotFound
    case 13, 1: return core.PermissionDenied
    case 21: return core.IsDirectory
    case 20: return core.NotDirectory
    case 17: return core.AlreadyExists
    case 22: return core.InvalidArgument
    case 12: return core.OutOfMemory
    else: return core.IoFailure
    }
}

// A NUL-terminated copy of s in the state's scratch buffer (st.msg is not
// used: traps may be building a message); 0 when s contains a NUL.
cpath :: fn(st: *State, b: *Buf, s: string) -> uint {
    b.n = 0
    for i in 0..len(s) {
        if s[i] == 0 { return 0 }
    }
    buf_str(b, s)
    buf_byte(b, 0)
    return b.p
}

// ---- Reader, Writer -----------------------------------------------------------------------

rt_read :: fn(data: any, buf: []u8) -> (n: int, err: Error) {
    if len(buf) == 0 { return 0, ok }
    p := slice_addr(buf)
    _ = buf[0]
    got := 0
    while got < len(buf) {
        r := sys3(SYS_READ, 0, cast(int, p) + got, len(buf) - got)
        if r == -4 { continue }
        if r < 0 {
            if got == 0 { return 0, core.IoFailure }
            break
        }
        if r == 0 { break }
        got += r
    }
    return got, ok
}

out :: fn(data: any, p: uint, n: int) -> Error {
    if n == 0 { return ok }
    st := state()
    arg := host_arg(data)
    if arg == 2 {
        buf_put(&st.capt, p, n)
        return ok
    }
    if arg == 1 {
        flush_out(st)
        if !write_fd(2, p, n) { return core.IoFailure }
        return ok
    }
    if n >= 65536 {
        flush_out(st)
        if !write_fd(1, p, n) { return core.IoFailure }
        return ok
    }
    if st.out.n + n > 65536 { flush_out(st) }
    buf_put(&st.out, p, n)
    return ok
}

rt_write :: fn(data: any, bytes: []u8) -> Error {
    if len(bytes) > 0 { _ = bytes[0] }
    return out(data, slice_addr(bytes), len(bytes))
}

rt_write_str :: fn(data: any, s: string) -> Error { return out(data, str_addr(s), len(s)) }

// ---- Fs -----------------------------------------------------------------------------------

// spec core.fs.detail: os is the Linux errno (0 if none).
fsd :: fn(op: core.FsOp, path: string, os: int) -> core.FsDetail {
    return core.FsDetail.{ op = op, path = path, os = os }
}

file_fd :: fn(st: *State, f: core.File) -> int {
    h := f.handle
    if h == 0 || h > cast(u64, st.files.n / 8) { return -1 }
    return bitcast(i64, buf_u64_at(&st.files, cast(int, h - 1)))
}

rt_open :: fn(data: any, path: string, mode: core.OpenMode) -> (core.File, Error(core.FsDetail)) {
    st := state()
    tmp: Buf
    p := cpath(st, &tmp, path)
    defer unmap(tmp.p, tmp.cap)
    if p == 0 { return core.File.{}, core.InvalidArgument, fsd(.open, path, 0) }
    flags := 0x80000
    switch mode {
    case .read: flags |= 0
    case .write_create, .write_executable: flags |= 1 | 0x40 | 0x200
    case .append: flags |= 1 | 0x40 | 0x400
    }
    fd := sys4(SYS_OPENAT, AT_FDCWD, cast(int, p), flags, 438)
    if fd < 0 { return core.File.{}, errno_err(-fd), fsd(.open, path, -fd) }
    sb := scratch(st)
    if sys2(SYS_FSTAT, fd, cast(int, sb)) == 0 {
        m := ld32(sb + 16)
        if m & 61440 == 16384 {
            _ = sys1(SYS_CLOSE, fd)
            return core.File.{}, core.IsDirectory, fsd(.open, path, 21)
        }
        // core.fs.executable: executable by everyone who may read it
        if mode == .write_executable { _ = sys2(SYS_FCHMOD, fd, cast(int, m & 4095 | (m & 292) >> 2)) }
    }
    n := st.files.n / 8
    i := 0
    while i < n && bitcast(i64, buf_u64_at(&st.files, i)) >= 0 { i += 1 }
    if i == n { buf_push_u64(&st.files, 0) }
    buf_set_u64(&st.files, i, bitcast(u64, cast(i64, fd)))
    return core.File.{ handle = cast(u64, i + 1) }, ok
}

// 256 bytes of scratch memory in the state.
scratch :: fn(st: *State) -> uint {
    unsafe { return cast(uint, raw.block_of(&st.scratch).addr) }
}

rt_close :: fn(data: any, f: core.File) -> Error(core.FsDetail) {
    st := state()
    fd := file_fd(st, f)
    if fd < 0 { return core.InvalidArgument, fsd(.close, "", 0) }
    buf_set_u64(&st.files, cast(int, f.handle - 1), 0xFFFF_FFFF_FFFF_FFFF)
    r := sys1(SYS_CLOSE, fd)
    if r < 0 { return core.IoFailure, fsd(.close, "", -r) }
    return ok
}

rt_fread :: fn(data: any, f: core.File, buf: []u8) -> (n: int, err: Error(core.FsDetail)) {
    st := state()
    fd := file_fd(st, f)
    if fd < 0 { return 0, core.InvalidArgument, fsd(.read, "", 0) }
    if len(buf) == 0 { return 0, ok }
    p := slice_addr(buf)
    _ = buf[0]
    got := 0
    while got < len(buf) {
        r := sys3(SYS_READ, fd, cast(int, p) + got, len(buf) - got)
        if r == -4 { continue }
        if r < 0 { return got, core.IoFailure, fsd(.read, "", -r) }
        if r == 0 { break }
        got += r
    }
    return got, ok
}

rt_fwrite :: fn(data: any, f: core.File, bytes: []u8) -> Error(core.FsDetail) {
    st := state()
    fd := file_fd(st, f)
    if fd < 0 { return core.InvalidArgument, fsd(.write, "", 0) }
    if len(bytes) == 0 { return ok }
    _ = bytes[0]
    if !write_fd(fd, slice_addr(bytes), len(bytes)) { return core.IoFailure, fsd(.write, "", 0) }
    return ok
}

rt_fsize :: fn(data: any, f: core.File) -> (n: int, err: Error(core.FsDetail)) {
    st := state()
    fd := file_fd(st, f)
    if fd < 0 { return 0, core.InvalidArgument, fsd(.size, "", 0) }
    sb := scratch(st)
    r := sys2(SYS_FSTAT, fd, cast(int, sb))
    if r != 0 { return 0, core.IoFailure, fsd(.size, "", -r) }
    return bitcast(i64, ld64(sb + 48)), ok
}

rt_remove :: fn(data: any, path: string) -> Error(core.FsDetail) {
    st := state()
    tmp: Buf
    p := cpath(st, &tmp, path)
    defer unmap(tmp.p, tmp.cap)
    if p == 0 { return core.InvalidArgument, fsd(.remove, path, 0) }
    r := sys3(SYS_UNLINKAT, AT_FDCWD, cast(int, p), 0)
    if r == -21 { r = sys3(SYS_UNLINKAT, AT_FDCWD, cast(int, p), 0x200) }
    if r < 0 { return errno_err(-r), fsd(.remove, path, -r) }
    return ok
}

rt_list :: fn(data: any, a: *Allocator, path: string) -> ([]string, Error(core.FsDetail)) {
    st := state()
    tmp: Buf
    p := cpath(st, &tmp, path)
    defer unmap(tmp.p, tmp.cap)
    if p == 0 { return _, core.InvalidArgument, fsd(.list_dir, path, 0) }
    fd := sys4(SYS_OPENAT, AT_FDCWD, cast(int, p), 0x80000 | 0x4000, 0)
    if fd < 0 { return _, errno_err(-fd), fsd(.list_dir, path, -fd) }
    // names: NUL-separated in `names`, their offsets in `offs`
    names: Buf
    defer unmap(names.p, names.cap)
    offs: Buf
    defer unmap(offs.p, offs.cap)
    d: Buf
    defer unmap(d.p, d.cap)
    buf_reserve(&d, 65536)
    while true {
        r := sys3(SYS_GETDENTS64, fd, cast(int, d.p), 65536)
        if r < 0 {
            _ = sys1(SYS_CLOSE, fd)
            return _, errno_err(-r), fsd(.list_dir, path, -r)
        }
        if r == 0 { break }
        at := 0
        while at < r {
            e := d.p + cast(uint, at)
            reclen := cast(int, ld16(e + 16))
            nm := e + 19
            nl := cstr_len(nm)
            dot := nl == 1 && ld8(nm) == '.' || nl == 2 && ld8(nm) == '.' && ld8(nm + 1) == '.'
            if !dot {
                buf_push_u64(&offs, cast(u64, names.n) << 16 | cast(u64, nl))
                buf_put(&names, nm, nl)
            }
            at += reclen
        }
    }
    _ = sys1(SYS_CLOSE, fd)
    n := offs.n / 8
    // insertion sort by bytes
    for i in 1..n {
        x := buf_u64_at(&offs, i)
        j := i - 1
        while j >= 0 && name_less(names.p, x, buf_u64_at(&offs, j)) {
            buf_set_u64(&offs, j + 1, buf_u64_at(&offs, j))
            j -= 1
        }
        buf_set_u64(&offs, j + 1, x)
    }
    if n == 0 { return []string.{}, ok }
    arr: []string
    unsafe {
        blk, err := a.alloc(a.data, 24 * n, 8)
        if err != ok { return _, core.OutOfMemory, fsd(.list_dir, path, 0) }
        raw.fill(blk.addr, 0, 24 * n)
        arr = raw.make_slice(string, blk, n)
        for i in 0..n {
            x := buf_u64_at(&offs, i)
            nl := cast(int, x & 0xFFFF)
            sb, e2 := a.alloc(a.data, max(nl, 1), 1)
            if e2 != ok { return _, core.OutOfMemory, fsd(.list_dir, path, 0) }
            mcopy(cast(uint, sb.addr), names.p + cast(uint, x >> 16), nl)
            arr[i] = raw.make_string(sb, nl)
        }
    }
    return arr, ok
}

name_less :: fn(base: uint, x: u64, y: u64) -> bool {
    xp := base + cast(uint, x >> 16)
    yp := base + cast(uint, y >> 16)
    xn := cast(int, x & 0xFFFF)
    yn := cast(int, y & 0xFFFF)
    for i in 0..min(xn, yn) {
        a := ld8(xp + cast(uint, i))
        b := ld8(yp + cast(uint, i))
        if a != b { return a < b }
    }
    return xn < yn
}

// ---- Clock, Process -----------------------------------------------------------------------

clock_ns :: fn(id: int) -> i64 {
    st := state()
    sb := scratch(st)
    _ = sys2(SYS_CLOCK_GETTIME, id, cast(int, sb))
    return bitcast(i64, ld64(sb)) *% 1_000_000_000 +% bitcast(i64, ld64(sb + 8))
}

rt_mono :: fn(data: any) -> i64 { return clock_ns(1) }

rt_wall :: fn(data: any) -> i64 { return clock_ns(0) }

rt_env :: fn(data: any, name: string) -> ?string {
    st := state()
    for i in 0..len(name) {
        if name[i] == 0 { return none }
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
        if !m || ld8(s + cast(uint, nl)) != '=' { continue }
        v := s + cast(uint, nl + 1)
        return host_string(st, v, cstr_len(v))
    }
    return none
}
