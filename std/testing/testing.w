// std/testing: fakes for tests. `failing` is an allocator that fails from
// its n-th allocation on, for sweeps over every allocation an operation
// makes; `faulty_reader` reads a slice in short pieces and can fail at an
// offset, for every consumer of a stream. The capability fakes:
// `mem_files_fs` is a file system in memory, `fake_clock` a clock that
// moves only when told to (or when something sleeps), `fake_process` a
// process whose child programs are W functions writing their output into
// a `MemFiles`. A deterministic `Random` is `random.gen_random`.
//
// Errors: `OutOfMemory` from `failing`; `IoFailure` from `faulty_reader`;
// the `Fs` errors of spec core.fs.errors from `mem_files_fs`.
core :: import "std/core"
raw  :: import "std/raw"
list :: import "std/list"
str  :: import "std/str"

// The error of a failing allocator.
pub OutOfMemory :: core.OutOfMemory
// The error of a faulty reader at its fault.
pub IoFailure :: core.IoFailure
// A source of bytes (`core.Reader`).
pub Reader :: core.Reader
// A sink of bytes (`core.Writer`).
pub Writer :: core.Writer
// The capabilities the fakes implement.
pub Fs      :: core.Fs
pub Clock   :: core.Clock
pub Process :: core.Process
// The types of their members.
pub File       :: core.File
pub OpenMode   :: core.OpenMode
pub FsDetail   :: core.FsDetail
pub FileInfo   :: core.FileInfo
pub Command    :: core.Command
pub Child      :: core.Child
pub ExitStatus :: core.ExitStatus
pub ProcDetail :: core.ProcDetail

// An allocator that fails (`failing`).
pub Failing :: struct {
    parent: *Allocator
    left:   int     // allocations that still succeed
    made:   int     // allocations attempted
}

// Returns the state of an allocator whose first n allocations succeed,
// from parent, and whose later ones fail with `OutOfMemory`; free always
// works.
//
// An OOM sweep runs an operation with n = 0, 1, 2, … until it succeeds,
// and checks that each failure leaves its object unchanged and leaks
// nothing.
pub failing :: fn(parent: *Allocator, n: int) -> Failing
    requires n >= 0
{
    return Failing.{ parent = parent, left = n }
}

// Returns the allocator of f.
//
// f must outlive it. It has no `resize`, so every growth allocates.
pub failing_allocator :: fn(f: *Failing) -> Allocator {
    return Allocator.{ data = to_any(f), alloc = failing_alloc, free = failing_free }
}

// Returns the number of allocations f was asked for, failed ones included.
//
// Pure.
pub attempts :: fn(f: *Failing) -> int { return f.made }

failing_alloc :: unsafe fn(data: any, size: int, align: int) -> (raw.Block, Error) {
    f := from_any(Failing, data)
    f.made += 1
    if f.left == 0 { return _, OutOfMemory }
    f.left -= 1
    return f.parent.alloc(f.parent.data, size, align)
}

failing_free :: unsafe fn(data: any, block: raw.Block) {
    f := from_any(Failing, data)
    f.parent.free(f.parent.data, block)
}

// The state of a reader over a slice that misbehaves (`faulty_reader`):
// plain data, so a literal makes one.
pub Faulty :: struct {
    pub b:       []u8   // the bytes to read (a view)
    pub pos:     int    // the offset of the next byte
    pub chunk:   int    // the most bytes one read returns; 0 means no limit
    pub fail_at: ?int   // the offset at which reads fail with `IoFailure`
}

// Returns a Reader that reads f.b from f.pos on, at most f.chunk bytes per
// call, and fails with `IoFailure` once it reaches f.fail_at (where it
// would otherwise return a byte or the end).
//
// f must outlive the Reader.
pub faulty_reader :: fn(f: *Faulty) -> Reader {
    return Reader.{ data = to_any(f), read = faulty_read }
}

faulty_read :: fn(data: any, buf: []u8) -> (n: int, err: Error) {
    f := from_any(Faulty, data)
    end := len(f.b)
    if at := f.fail_at {
        if f.pos >= at { return 0, IoFailure }
        end = min(end, at)
    }
    k := min(len(buf), end - f.pos)
    if f.chunk > 0 { k = min(k, f.chunk) }
    for i in 0..k { buf[i] = f.b[f.pos + i] }
    f.pos += k
    return k, ok
}

// ---- a file system in memory ------------------------------------------------------------------

// The state of a file system in memory (`mem_files`): its files and
// directories, and its open files. Paths are names: `a/b` is the entry
// `b` of the directory `a`; `.` (and "") is the top directory, which
// always exists.
pub MemFiles :: struct {
    a:       *Allocator
    entries: list.List(MemEntry)
    handles: list.List(MemHandle)
    pub now: i64        // the mtime_ns that writes and new entries get
}

MemEntry :: struct {
    path: string        // owned; "" when the entry was removed
    dir:  bool
    data: list.List(u8)
    mtime: i64
}

MemHandle :: struct {
    entry: int          // index + 1; 0 when closed
    pos:   int
    write: bool
    append: bool
}

// Returns an empty file system in memory whose entries are allocated
// from a.
//
// Release it with `mem_files_release`.
pub mem_files :: fn(a: *Allocator) -> MemFiles {
    return MemFiles.{ a = a, entries = list.init(a), handles = list.init(a) }
}

// Frees everything m allocated; m is then empty.
pub mem_files_release :: fn(m: *MemFiles) {
    for e in list.items(&m.entries) {
        en := e
        if len(en.path) > 0 { str.free(m.a, en.path) }
        list.release(&en.data)
    }
    list.release(&m.entries)
    list.release(&m.handles)
}

// Returns the Fs of m: every member, failing as spec core.fs.errors says
// (a directory that is not empty cannot be removed: `IoFailure`).
//
// m must outlive it. Its details have `os` 0.
pub mem_files_fs :: fn(m: *MemFiles) -> Fs {
    return Fs.{ data = to_any(m), open = mf_open, close = mf_close, read = mf_read, write = mf_write,
        size = mf_size, remove = mf_remove, list_dir = mf_list_dir, stat = mf_stat, mkdir = mf_mkdir,
        rename = mf_rename }
}

// Adds a file at path with the given contents (replacing one), for a
// test's setup; its directory must exist.
//
// Errors: as `Fs.open` with `.write_create`, and `OutOfMemory`.
pub mem_files_add :: fn(m: *MemFiles, path: string, contents: string) -> Error {
    f := mem_files_fs(m)
    file, err := f.open(f.data, path, .write_create)
    if err != ok { return err }
    err = f.write(f.data, file, sbytes(contents))
    cerr := f.close(f.data, file)
    if err != ok { return err }
    return cerr
}

// The index of the live entry path; -1 if none (and for a path with a
// NUL: the hidden pipes of fake_process have one).
mf_find :: fn(m: *MemFiles, path: string) -> int {
    for i in 0..len(path) {
        if path[i] == 0 { return -1 }
    }
    for e, i in list.items(&m.entries) {
        if len(e.path) > 0 && e.path == path { return i }
    }
    return -1
}

// The directory part of path ("" for a name at the top).
mf_parent :: fn(path: string) -> string {
    i := len(path) - 1
    while i >= 0 && path[i] != '/' { i -= 1 }
    if i <= 0 { return "" }
    return path[..i]
}

mf_top :: fn(path: string) -> bool { return path == "" || path == "." }

// Checks the path for a new entry: ok, or the error of a missing or
// non-directory parent, or InvalidArgument.
mf_check :: fn(m: *MemFiles, path: string) -> Error {
    for i in 0..len(path) {
        if path[i] == 0 { return core.InvalidArgument }
    }
    if mf_top(path) { return core.IsDirectory }
    p := mf_parent(path)
    if mf_top(p) { return ok }
    k := mf_find(m, p)
    if k < 0 {
        // a file above it: NotDirectory
        q := p
        while !mf_top(q) {
            j := mf_find(m, q)
            if j >= 0 && !list.get(&m.entries, j).dir { return core.NotDirectory }
            q = mf_parent(q)
        }
        return core.NotFound
    }
    if !list.get(&m.entries, k).dir { return core.NotDirectory }
    return ok
}

// A new entry; -1 when out of memory.
mf_add :: fn(m: *MemFiles, path: string, dir: bool) -> int {
    p, err := str.clone(m.a, path)
    if err != ok { return -1 }
    e := MemEntry.{ path = p, dir = dir, data = list.init(m.a), mtime = m.now }
    if list.push(&m.entries, e) != ok {
        str.free(m.a, p)
        return -1
    }
    return list.count(&m.entries) - 1
}

mf_handle :: fn(m: *MemFiles, f: File) -> ?*MemHandle {
    h := cast(int, f.handle)
    if h <= 0 || h > list.count(&m.handles) { return none }
    p := &list.items(&m.handles)[h - 1]
    if p.entry == 0 { return none }
    return p
}

mf_open :: fn(data: any, path: string, mode: OpenMode) -> (File, Error(FsDetail)) {
    m := from_any(MemFiles, data)
    d := FsDetail.{ op = .open, path = path }
    k := mf_find(m, path)
    if k >= 0 && list.get(&m.entries, k).dir { return _, core.IsDirectory, d }
    if k < 0 {
        err := mf_check(m, path)
        if err != ok { return _, err, d }
        if mode == .read { return _, core.NotFound, d }
        k = mf_add(m, path, false)
        if k < 0 { return _, core.OutOfMemory, d }
    }
    e := &list.items(&m.entries)[k]
    if mode == .write_create || mode == .write_executable {
        list.clear(&e.data)
        e.mtime = m.now
    }
    h := MemHandle.{ entry = k + 1, write = mode != .read, append = mode == .append }
    if list.push(&m.handles, h) != ok { return _, core.OutOfMemory, d }
    return File.{ handle = cast(u64, list.count(&m.handles)) }, ok
}

mf_close :: fn(data: any, f: File) -> Error(FsDetail) {
    m := from_any(MemFiles, data)
    if h := mf_handle(m, f) {
        h.entry = 0
        return ok
    }
    return core.InvalidArgument, FsDetail.{ op = .close }
}

mf_read :: fn(data: any, f: File, buf: []u8) -> (n: int, err: Error(FsDetail)) {
    m := from_any(MemFiles, data)
    if h := mf_handle(m, f) {
        e := &list.items(&m.entries)[h.entry - 1]
        if len(e.path) == 0 || h.write { return 0, core.IoFailure, FsDetail.{ op = .read } }
        b := list.items(&e.data)
        k := min(len(buf), len(b) - h.pos)
        for i in 0..k { buf[i] = b[h.pos + i] }
        h.pos += k
        return k, ok
    }
    return 0, core.InvalidArgument, FsDetail.{ op = .read }
}

mf_write :: fn(data: any, f: File, bytes: []u8) -> Error(FsDetail) {
    m := from_any(MemFiles, data)
    if h := mf_handle(m, f) {
        e := &list.items(&m.entries)[h.entry - 1]
        if len(e.path) == 0 || !h.write { return core.IoFailure, FsDetail.{ op = .write } }
        if h.append { h.pos = list.count(&e.data) }
        for i in 0..len(bytes) {
            if h.pos < list.count(&e.data) {
                list.set(&e.data, h.pos, bytes[i])
            } else if list.push(&e.data, bytes[i]) != ok {
                return core.OutOfMemory, FsDetail.{ op = .write }
            }
            h.pos += 1
        }
        e.mtime = m.now
        return ok
    }
    return core.InvalidArgument, FsDetail.{ op = .write }
}

mf_size :: fn(data: any, f: File) -> (n: int, err: Error(FsDetail)) {
    m := from_any(MemFiles, data)
    if h := mf_handle(m, f) {
        e := &list.items(&m.entries)[h.entry - 1]
        return list.count(&e.data), ok
    }
    return 0, core.InvalidArgument, FsDetail.{ op = .size }
}

// Whether the directory path has entries.
mf_has_children :: fn(m: *MemFiles, path: string) -> bool {
    for e in list.items(&m.entries) {
        if len(e.path) > 0 && mf_parent(e.path) == path { return true }
    }
    return false
}

mf_remove :: fn(data: any, path: string) -> Error(FsDetail) {
    m := from_any(MemFiles, data)
    d := FsDetail.{ op = .remove, path = path }
    k := mf_find(m, path)
    if k < 0 {
        err := mf_check(m, path)
        if err == ok || err == core.IsDirectory { err = core.NotFound }
        if mf_top(path) { err = core.IoFailure }
        return err, d
    }
    e := &list.items(&m.entries)[k]
    if e.dir && mf_has_children(m, path) { return core.IoFailure, d }
    str.free(m.a, e.path)
    e.path = ""
    list.release(&e.data)
    e.data = list.init(m.a)
    return ok
}

mf_list_dir :: fn(data: any, a: *Allocator, path: string) -> ([]string, Error(FsDetail)) {
    m := from_any(MemFiles, data)
    d := FsDetail.{ op = .list_dir, path = path }
    dir := path
    if mf_top(path) {
        dir = ""
    } else {
        k := mf_find(m, path)
        if k < 0 {
            err := mf_check(m, path)
            if err == ok { err = core.NotFound }
            return _, err, d
        }
        if !list.get(&m.entries, k).dir { return _, core.NotDirectory, d }
    }
    names: list.List(string) = list.init(a)
    for e in list.items(&m.entries) {
        if len(e.path) == 0 || mf_parent(e.path) != dir { continue }
        base := e.path[len(dir)..]
        if len(dir) > 0 { base = e.path[len(dir) + 1..] }
        s, err := str.clone(a, base)
        if err == ok {
            err = list.push(&names, s)
            if err != ok { str.free(a, s) }
        }
        if err != ok {
            for x in list.items(&names) { str.free(a, x) }
            list.release(&names)
            return _, core.OutOfMemory, d
        }
    }
    xs := list.items(&names)
    for i in 1..len(xs) {
        x := xs[i]
        j := i - 1
        while j >= 0 && str.compare(xs[j], x) > 0 {
            xs[j + 1] = xs[j]
            j -= 1
        }
        xs[j + 1] = x
    }
    return list.take(&names), ok
}

mf_stat :: fn(data: any, path: string) -> (FileInfo, Error(FsDetail)) {
    m := from_any(MemFiles, data)
    if mf_top(path) { return FileInfo.{ kind = .dir }, ok }
    k := mf_find(m, path)
    if k < 0 {
        err := mf_check(m, path)
        if err == ok { err = core.NotFound }
        return _, err, FsDetail.{ op = .stat, path = path }
    }
    e := &list.items(&m.entries)[k]
    if e.dir { return FileInfo.{ kind = .dir, mtime_ns = e.mtime }, ok }
    return FileInfo.{ kind = .file, size = list.count(&e.data), mtime_ns = e.mtime }, ok
}

mf_mkdir :: fn(data: any, path: string) -> Error(FsDetail) {
    m := from_any(MemFiles, data)
    d := FsDetail.{ op = .mkdir, path = path }
    if mf_top(path) || mf_find(m, path) >= 0 { return core.AlreadyExists, d }
    err := mf_check(m, path)
    if err != ok { return err, d }
    if mf_add(m, path, true) < 0 { return core.OutOfMemory, d }
    return ok
}

mf_rename :: fn(data: any, from: string, to: string) -> Error(FsDetail) {
    m := from_any(MemFiles, data)
    d := FsDetail.{ op = .rename, path = from }
    k := mf_find(m, from)
    if k < 0 {
        err := mf_check(m, from)
        if err == ok || err == core.IsDirectory { err = core.NotFound }
        return err, d
    }
    if from == to { return ok }
    err := mf_check(m, to)
    if err != ok { return err, d }
    if list.get(&m.entries, k).dir && str.starts_with(to, from) && len(to) > len(from) && to[len(from)] == '/' {
        return core.InvalidArgument, d
    }
    j := mf_find(m, to)
    if j >= 0 {
        if list.get(&m.entries, j).dir { return core.IsDirectory, d }
        _ = mf_remove(data, to)
    }
    // the entry and, for a directory, everything below it
    for i in 0..list.count(&m.entries) {
        e := &list.items(&m.entries)[i]
        if len(e.path) == 0 { continue }
        if i != k && !(str.starts_with(e.path, from) && len(e.path) > len(from) && e.path[len(from)] == '/') { continue }
        b := str.builder(m.a)
        e2 := str.append(&b, to)
        if e2 == ok { e2 = str.append(&b, e.path[len(from)..]) }
        if e2 != ok {
            str.builder_release(&b)
            return core.OutOfMemory, d
        }
        str.free(m.a, e.path)
        e.path = str.finish(&b)
    }
    return ok
}

// ---- a clock that moves when told -------------------------------------------------------------

// The state of a fake clock (`fake_clock`): plain data, so a literal makes
// one, and a test sets or advances the times directly.
pub FakeClock :: struct {
    pub mono: i64       // what monotonic returns
    pub wall: i64       // what wall returns
    pub slept: i64      // the nanoseconds sleep was asked for in total
}

// Returns a Clock that reads c's times; its sleep advances both by the
// time asked for (and adds it to c.slept) instead of waiting.
//
// c must outlive it.
pub fake_clock :: fn(c: *FakeClock) -> Clock {
    return Clock.{ data = to_any(c), monotonic = fc_mono, wall = fc_wall, sleep = fc_sleep }
}

fc_mono :: fn(data: any) -> i64 { return from_any(FakeClock, data).mono }
fc_wall :: fn(data: any) -> i64 { return from_any(FakeClock, data).wall }
fc_sleep :: fn(data: any, ns: i64) {
    c := from_any(FakeClock, data)
    c.mono += ns
    c.wall += ns
    c.slept += ns
}

// ---- a process whose children are functions --------------------------------------------------

// A child program of `fake_process`: it may write its standard output to
// out, and returns its exit status.
pub FakeProgram :: fn(ctx: any, cmd: Command, out: *Writer) -> int

// The state of a fake process (`fake_process`): its environment and the
// function that plays every child program.
pub FakeProcess :: struct {
    pub files:   *MemFiles      // where the children's pipes are: use mem_files_fs(files) to read them
    pub env:     []string       // the environment, NAME=VALUE entries
    pub ctx:     any            // passed to program
    pub program: FakeProgram
    pub spawned: int            // the number of children spawned
    codes:       list.List(int) // per child (pid - 1): its status; -1 once waited for
}

// Returns the state of a fake process with environment env (a view)
// whose children are calls of program, with their pipes in files.
//
// Release it with `fake_process_release`.
pub fake_process_state :: fn(files: *MemFiles, env: []string, ctx: any, program: FakeProgram) -> FakeProcess {
    return FakeProcess.{ files = files, env = env, ctx = ctx, program = program, codes = list.init(files.a) }
}

// Frees what p allocated.
pub fake_process_release :: fn(p: *FakeProcess) { list.release(&p.codes) }

// Returns the Process of p. Its spawn runs p.program at once, with the
// command and a writer: for a child whose stdout is `.pipe` the writer
// fills a file of p.files that the child's stdout handle reads (other
// streams are discarded, and a stdin or stderr pipe is an empty file);
// wait returns the program's status.
//
// p must outlive it.
pub fake_process :: fn(p: *FakeProcess) -> Process {
    return Process.{ data = to_any(p), env = fp_env, spawn = fp_spawn, wait = fp_wait }
}

fp_env :: fn(data: any, name: string) -> ?string {
    p := from_any(FakeProcess, data)
    for e in p.env {
        k, v, found := str.cut(e, "=")
        if found && k == name { return v }
    }
    return none
}

// A pipe of a child: a hidden file (its name has a NUL, which paths
// cannot) opened for reading or writing.
fp_pipe :: fn(p: *FakeProcess, write: bool) -> (File, Error) {
    m := p.files
    k := mf_add(m, "\x00pipe", false)
    if k < 0 { return _, core.OutOfMemory }
    h := MemHandle.{ entry = k + 1, write = write }
    if list.push(&m.handles, h) != ok { return _, core.OutOfMemory }
    return File.{ handle = cast(u64, list.count(&m.handles)) }, ok
}

fp_spawn :: fn(data: any, cmd: Command) -> (Child, Error(ProcDetail)) {
    p := from_any(FakeProcess, data)
    d := ProcDetail.{ op = .spawn, path = cmd.path }
    c := Child.{ pid = list.count(&p.codes) + 1 }
    if cmd.stdout == .pipe {
        f, err := fp_pipe(p, false)
        if err != ok { return _, err, d }
        c.stdout = f
    }
    if cmd.stdin == .pipe {
        f, err := fp_pipe(p, true)
        if err != ok { return _, err, d }
        c.stdin = f
    }
    if cmd.stderr == .pipe {
        f, err := fp_pipe(p, false)
        if err != ok { return _, err, d }
        c.stderr = f
    }
    // (after the pipes: the writer points into the entries)
    count := 0
    out := discard_writer(&count)
    if cmd.stdout == .pipe {
        h := list.get(&p.files.handles, cast(int, c.stdout.handle) - 1)
        out = Writer.{ data = to_any(&list.items(&p.files.entries)[h.entry - 1].data), write = list_write,
            write_str = list_write_str }
    }
    code := p.program(p.ctx, cmd, &out)
    if list.push(&p.codes, code) != ok { return _, core.OutOfMemory, d }
    p.spawned += 1
    return c, ok
}

fp_wait :: fn(data: any, c: Child) -> (ExitStatus, Error(ProcDetail)) {
    p := from_any(FakeProcess, data)
    if c.pid <= 0 || c.pid > list.count(&p.codes) || list.get(&p.codes, c.pid - 1) < 0 {
        return _, core.InvalidArgument, ProcDetail.{ op = .wait }
    }
    code := list.get(&p.codes, c.pid - 1)
    list.set(&p.codes, c.pid - 1, -1)
    return ExitStatus.{ code = code }, ok
}

discard_writer :: fn(count: *int) -> Writer {
    return Writer.{ data = to_any(count), write = discard_write, write_str = discard_write_str }
}
discard_write :: fn(data: any, b: []u8) -> Error {
    from_any(int, data).* += len(b)
    return ok
}
discard_write_str :: fn(data: any, s: string) -> Error {
    from_any(int, data).* += len(s)
    return ok
}
list_write :: fn(data: any, b: []u8) -> Error { return list.push_slice(from_any(list.List(u8), data), b) }
list_write_str :: fn(data: any, s: string) -> Error {
    return list.push_slice(from_any(list.List(u8), data), sbytes(s))
}

// A read-only view of the bytes of s (the callers do not write to it).
sbytes :: fn(s: string) -> []u8 {
    r := []u8.{}
    if len(s) == 0 { return r }
    unsafe { r = raw.make_slice(u8, raw.string_block(s), len(s)) }
    return r
}
