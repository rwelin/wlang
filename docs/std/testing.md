# std/testing

Fakes for tests. Each fake is a state, made by the
function named for its type (`failing` makes a `Failing`, `mem_files` a
`MemFiles`, `fake_process` a `FakeProcess`; `Faulty` and `FakeClock`
are plain data, made by a literal), and an adapter named for the
capability it gives (`allocator`, `reader`, `fs`, `clock`, `process`).
`failing` is an allocator that fails from its n-th allocation on, for
sweeps over every allocation an operation makes; a `Faulty` reader reads
a slice in short pieces and can fail at an offset, for every consumer of
a stream; `MemFiles` is a file system in memory, `FakeClock` a clock
that moves only when told to (or when something sleeps), `FakeProcess`
a process whose child programs are W functions writing their output
into a `MemFiles`. A deterministic `Random` is `random.gen_random`.

Errors: `OutOfMemory` from `allocator`; `IoFailure` from `reader`;
the `Fs` errors of spec core.fs.errors from `fs`.

Declarations: [`OutOfMemory`](#outofmemory) · [`IoFailure`](#iofailure) · [`Reader`](#reader) · [`Writer`](#writer) · [`Fs`](#fs-clock-process) · [`Clock`](#fs-clock-process) · [`Process`](#fs-clock-process) · [`File`](#file-openmode-fsdetail-fileinfo-command-child-exitstatus-procdetail) · [`OpenMode`](#file-openmode-fsdetail-fileinfo-command-child-exitstatus-procdetail) · [`FsDetail`](#file-openmode-fsdetail-fileinfo-command-child-exitstatus-procdetail) · [`FileInfo`](#file-openmode-fsdetail-fileinfo-command-child-exitstatus-procdetail) · [`Command`](#file-openmode-fsdetail-fileinfo-command-child-exitstatus-procdetail) · [`Child`](#file-openmode-fsdetail-fileinfo-command-child-exitstatus-procdetail) · [`ExitStatus`](#file-openmode-fsdetail-fileinfo-command-child-exitstatus-procdetail) · [`ProcDetail`](#file-openmode-fsdetail-fileinfo-command-child-exitstatus-procdetail) · [`Failing`](#failing) · [`failing`](#failing-1) · [`allocator`](#allocator) · [`attempts`](#attempts) · [`Faulty`](#faulty) · [`reader`](#reader-1) · [`MemFiles`](#memfiles) · [`mem_files`](#mem_files) · [`mem_files_release`](#mem_files_release) · [`fs`](#fs) · [`mem_files_add`](#mem_files_add) · [`FakeClock`](#fakeclock) · [`clock`](#clock) · [`FakeProgram`](#fakeprogram) · [`FakeProcess`](#fakeprocess) · [`fake_process`](#fake_process) · [`fake_process_release`](#fake_process_release) · [`process`](#process)

## `OutOfMemory`

```w
pub OutOfMemory :: core.OutOfMemory
```

The error of a failing allocator.

## `IoFailure`

```w
pub IoFailure :: core.IoFailure
```

The error of a faulty reader at its fault.

## `Reader`

```w
pub Reader :: core.Reader
```

A source of bytes (`core.Reader`).

## `Writer`

```w
pub Writer :: core.Writer
```

A sink of bytes (`core.Writer`).

## `Fs`, `Clock`, `Process`

```w
pub Fs      :: core.Fs
pub Clock   :: core.Clock
pub Process :: core.Process
```

The capabilities the fakes implement.

## `File`, `OpenMode`, `FsDetail`, `FileInfo`, `Command`, `Child`, `ExitStatus`, `ProcDetail`

```w
pub File       :: core.File
pub OpenMode   :: core.OpenMode
pub FsDetail   :: core.FsDetail
pub FileInfo   :: core.FileInfo
pub Command    :: core.Command
pub Child      :: core.Child
pub ExitStatus :: core.ExitStatus
pub ProcDetail :: core.ProcDetail
```

The types of their members.

## `Failing`

```w
pub Failing :: struct { … }
```

An allocator that fails (`failing`).

## `failing`

```w
pub failing :: fn(parent: *Allocator, n: int) -> Failing
    requires n >= 0
```

Returns the state of an allocator whose first n allocations succeed,
from parent, and whose later ones fail with `OutOfMemory`; free always
works.

An OOM sweep runs an operation with n = 0, 1, 2, … until it succeeds,
and checks that each failure leaves its object unchanged and leaks
nothing.

Example:

```w
// an OOM sweep: every allocation of the operation fails once
n := 0
while true {
    f := testing.failing(sys.alloc, n)
    a := testing.allocator(&f)
    l: list.List(int) = list.init(&a)
    err := ok
    for i in 0..20 {
        if err == ok { err = list.push(&l, i) }
    }
    list.release(&l)
    if err == ok { break }
    assert(err == testing.OutOfMemory)
    n += 1
}
assert(n == 4)      // 4, 8, 16 and 32 elements
```

## `allocator`

```w
pub allocator :: fn(f: *Failing) -> Allocator
```

Returns the allocator of f.

f must outlive it. It has no `resize`, so every growth allocates.

## `attempts`

```w
pub attempts :: fn(f: *Failing) -> int
```

Returns the number of allocations f was asked for, failed ones included.

Pure.

## `Faulty`

```w
pub Faulty :: struct {
    pub b:       []u8   // the bytes to read (a view)
    pub pos:     int    // the offset of the next byte
    pub chunk:   int    // the most bytes one read returns; 0 means no limit
    pub fail_at: ?int   // the offset at which reads fail with `IoFailure`
}
```

The state of a reader over a slice that misbehaves (`reader`):
plain data, so a literal makes one.

## `reader`

```w
pub reader :: fn(f: *Faulty) -> Reader
```

Returns a Reader that reads f.b from f.pos on, at most f.chunk bytes per
call, and fails with `IoFailure` once it reaches f.fail_at (where it
would otherwise return a byte or the end).

f must outlive the Reader.

Example:

```w
data := [5]u8.{ 1, 2, 3, 4, 5 }
f := testing.Faulty.{ b = data[..], chunk = 2, fail_at = 3 }
r := testing.reader(&f)
buf: [8]u8
n, err := io.read(&r, buf[..])
assert(n == 2 && err == ok)
n, err = io.read(&r, buf[..])
assert(n == 1 && err == ok)
n, err = io.read(&r, buf[..])
assert(n == 0 && err == testing.IoFailure)
```

## `MemFiles`

```w
pub MemFiles :: struct {
    pub now: i64        // the mtime_ns that writes and new entries get
    // … internal fields
}
```

The state of a file system in memory (`mem_files`): its files and
directories, and its open files. Paths are names: `a/b` is the entry
`b` of the directory `a`; `.` (and "") is the top directory, which
always exists.

## `mem_files`

```w
pub mem_files :: fn(a: *Allocator) -> MemFiles
```

Returns an empty file system in memory whose entries are allocated
from a.

Release it with `mem_files_release`.

## `mem_files_release`

```w
pub mem_files_release :: fn(m: *MemFiles)
```

Frees everything m allocated; m is then empty.

## `fs`

```w
pub fs :: fn(m: *MemFiles) -> Fs
```

Returns the Fs of m: every member, failing as spec core.fs.errors says
(a directory that is not empty cannot be removed: `IoFailure`).

m must outlive it. Its details have `os` 0.

## `mem_files_add`

```w
pub mem_files_add :: fn(m: *MemFiles, path: string, contents: string) -> Error
```

Adds a file at path with the given contents (replacing one), for a
test's setup; its directory must exist.

Errors: as `Fs.open` with `.write_create`, and `OutOfMemory`.

## `FakeClock`

```w
pub FakeClock :: struct {
    pub mono: i64       // what monotonic returns
    pub wall: i64       // what wall returns
    pub slept: i64      // the nanoseconds sleep was asked for in total
}
```

The state of a fake clock (`clock`): plain data, so a literal makes
one, and a test sets or advances the times directly.

## `clock`

```w
pub clock :: fn(c: *FakeClock) -> Clock
```

Returns a Clock that reads c's times; its sleep advances both by the
time asked for (and adds it to c.slept) instead of waiting.

c must outlive it.

## `FakeProgram`

```w
pub FakeProgram :: fn(ctx: any, cmd: Command, out: *Writer) -> int
```

A child program of a `FakeProcess`: it may write its standard output to
out, and returns its exit status.

## `FakeProcess`

```w
pub FakeProcess :: struct {
    pub files:   *MemFiles      // where the children's pipes are: use `fs(files)` to read them
    pub env:     []string       // the environment, NAME=VALUE entries
    pub ctx:     any            // passed to program
    pub program: FakeProgram
    pub spawned: int            // the number of children spawned
    // … internal fields
}
```

The state of a fake process (`process`): its environment and the
function that plays every child program.

## `fake_process`

```w
pub fake_process :: fn(files: *MemFiles, env: []string, ctx: any, program: FakeProgram) -> FakeProcess
```

Returns the state of a fake process with environment env (a view)
whose children are calls of program, with their pipes in files.

Release it with `fake_process_release`.

## `fake_process_release`

```w
pub fake_process_release :: fn(p: *FakeProcess)
```

Frees what p allocated.

## `process`

```w
pub process :: fn(p: *FakeProcess) -> Process
```

Returns the Process of p. Its spawn runs p.program at once, with the
command and a writer: for a child whose stdout is `.pipe` the writer
fills a file of p.files that the child's stdout handle reads (other
streams are discarded, and a stdin or stderr pipe is an empty file);
wait returns the program's status.

p must outlive it.

