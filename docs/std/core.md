# std/core

The capabilities of `System` and the core errors (spec §18.2,
§18.3). A capability is a struct of a `data: any` and function values;
the runtime builds the program's capabilities, and tests and tools may
build their own. Each capability has a module of wrapper functions
(`std/mem`, `std/io`, `std/fs`, `std/time`, `std/proc`, `std/random`)
that programs call instead of the members.

Errors: the codes here are shared by the whole library; modules
re-export the ones their APIs return (`fs.NotFound`).

Declarations: [`System`](#system) · [`ThreadPool`](#threadpool) · [`NoDetail`](#nodetail) · [`ShownBy`](#shownby) · [`shown_by`](#shown_by) · [`StaticId`](#staticid) · [`Allocator`](#allocator) · [`Reader`](#reader) · [`Writer`](#writer) · [`File`](#file) · [`OpenMode`](#openmode) · [`FsOp`](#fsop) · [`FsDetail`](#fsdetail) · [`FileKind`](#filekind) · [`FileInfo`](#fileinfo) · [`Fs`](#fs) · [`Clock`](#clock) · [`Stdio`](#stdio) · [`Command`](#command) · [`Child`](#child) · [`ExitStatus`](#exitstatus) · [`ProcOp`](#procop) · [`ProcDetail`](#procdetail) · [`Process`](#process) · [`Random`](#random) · [`OutOfMemory`](#outofmemory) · [`NotFound`](#notfound) · [`AlreadyExists`](#alreadyexists) · [`PermissionDenied`](#permissiondenied) · [`IsDirectory`](#isdirectory) · [`NotDirectory`](#notdirectory) · [`InvalidArgument`](#invalidargument) · [`InvalidUtf8`](#invalidutf8) · [`IoFailure`](#iofailure) · [`Unsupported`](#unsupported) · [`End`](#end) · [`UnexpectedEof`](#unexpectedeof) · [`InvalidData`](#invaliddata) · [`LimitExceeded`](#limitexceeded) · [`ChecksumMismatch`](#checksummismatch) · [`Timeout`](#timeout) · [`WouldBlock`](#wouldblock) · [`ConnectionRefused`](#connectionrefused) · [`ConnectionReset`](#connectionreset) · [`Closed`](#closed) · [`show_fs`](#show_fs) · [`show_proc`](#show_proc)

## `System`

```w
pub System :: struct {
    pub args:    []string       // program arguments; args[0] is the program path
    pub alloc:   *Allocator     // general-purpose heap
    pub stdin:   *Reader
    pub stdout:  *Writer
    pub stderr:  *Writer
    pub fs:      *Fs
    pub clock:   *Clock
    pub process: *Process
    pub random:  *Random        // random bytes (in `w test`: a fixed sequence per test)
}
```

Everything a program may use, given to `main` (spec §18.2).

A program passes on only what each function needs. `threads`, `net`
and `ui` are [later].

## `ThreadPool`

```w
pub ThreadPool :: struct { … }
```

[later] The System's thread pool (spec §15, std.thread.pool); a stub.

## `NoDetail`

```w
pub NoDetail :: struct {}
```

The detail type of a function whose last result is a plain `Error`
(spec §10.5, err.detail.form); also a universe alias.

## `ShownBy`

```w
pub ShownBy :: fn($D: type) -> type
```

The type of the tag that names the formatter of detail type D
(`errors.ShownBy`): `#tag shown_by(D, show)` on D's declaration.

## `shown_by`

```w
pub shown_by :: fn($D: type, f: fn(w: *Writer, err: Error, d: D) -> Error) -> ShownBy(D)
```

Returns the tag that makes f the formatter of detail type D
(`errors.shown_by`).

## `StaticId`

```w
pub StaticId :: struct { … }
```

The id of a key of a static registry (spec §13.11, ct.registry.opaque):
`static_id(R, "key")`; also a universe alias. Ids compare with `==`
and `!=`; `static_key(id)` is the key. The representation is internal.

## `Allocator`

```w
pub Allocator :: struct {
    pub data:  any
    // A block of size >= 0 bytes aligned to align (a power of two <=
    // 4096). Errors: `OutOfMemory`.
    pub alloc: unsafe fn(data: any, size: int, align: int) -> (raw.Block, Error)
    // Frees a live block returned by this allocator's alloc.
    pub free:  unsafe fn(data: any, block: raw.Block)
    // Optional (core.alloc.resize): grows or shrinks block to new_size bytes
    // in place; false if it cannot (block is then unchanged).
    pub resize: ?unsafe fn(data: any, block: raw.Block, new_size: int) -> bool
}
```

An allocator (spec §14.8): blocks of memory with checked headers.

Programs allocate through `std/mem` (`mem.new`, `mem.make`), not
through the members.

## `Reader`

```w
pub Reader :: struct {
    pub data: any
    // Reads up to len(buf) bytes into buf; 0 at the end of the stream.
    pub read: fn(data: any, buf: []u8) -> (n: int, err: Error)
}
```

A source of bytes.

## `Writer`

```w
pub Writer :: struct {
    pub data:      any
    // Writes all of bytes, or fails.
    pub write:     fn(data: any, b: []u8) -> Error
    // Writes all of s, or fails (core.writer.str).
    pub write_str: fn(data: any, s: string) -> Error
}
```

A sink of bytes.

## `File`

```w
pub File     :: struct { pub handle: u64 }
```

An open file of an `Fs`.

## `OpenMode`

```w
pub OpenMode :: enum { read; write_create; append; write_executable }
```

How `Fs.open` opens a file (spec core.fs.modes): write_executable is
write_create, and the file becomes executable (core.fs.executable).

## `FsOp`

```w
pub FsOp     :: enum { open; close; read; write; size; remove; list_dir; stat; mkdir; rename }
```

The `Fs` member that failed (spec core.fs.detail).

## `FsDetail`

```w
pub FsDetail :: struct {
    pub op:   FsOp
    pub path: string     // the path argument; "" for the handle-based members
    pub os:   int        // implementation-defined OS error number; 0 if none
}
```

The detail of every fallible `Fs` member (spec §10.5, core.fs.detail),
shown by `show_fs`.

## `FileKind`

```w
pub FileKind :: enum { file; dir; other }
```

What a path names (`FileInfo.kind`).

## `FileInfo`

```w
pub FileInfo :: struct {
    pub kind:     FileKind
    pub size:     int       // bytes (0 for a directory)
    pub mtime_ns: i64       // last modification, nanoseconds since 1970-01-01T00:00:00Z
}
```

What `Fs.stat` reports about a path.

## `Fs`

```w
pub Fs :: struct {
    pub data:     any
    pub open:     fn(data: any, path: string, mode: OpenMode) -> (File, Error(FsDetail))
    pub close:    fn(data: any, f: File) -> Error(FsDetail)
    pub read:     fn(data: any, f: File, buf: []u8) -> (n: int, err: Error(FsDetail))
    pub write:    fn(data: any, f: File, b: []u8) -> Error(FsDetail)
    pub size:     fn(data: any, f: File) -> (n: int, err: Error(FsDetail))
    pub remove:   fn(data: any, path: string) -> Error(FsDetail)
    pub list_dir: fn(data: any, a: *Allocator, path: string) -> ([]string, Error(FsDetail))
    pub stat:     ?fn(data: any, path: string) -> (FileInfo, Error(FsDetail))
    pub mkdir:    ?fn(data: any, path: string) -> Error(FsDetail)
    pub rename:   ?fn(data: any, from: string, to: string) -> Error(FsDetail)
}
```

A file system. Every member fails as spec core.fs.errors says.

Programs call the wrappers of `std/fs`. `stat`, `mkdir` and `rename`
are optional (core.cap.optional).

## `Clock`

```w
pub Clock :: struct {
    pub data:      any
    pub monotonic: fn(data: any) -> i64    // nanoseconds, arbitrary origin
    pub wall:      fn(data: any) -> i64    // nanoseconds since 1970-01-01T00:00:00Z
    pub sleep:     ?fn(data: any, ns: i64) // waits at least ns > 0 nanoseconds
}
```

A clock. Programs call the wrappers of `std/time`; `sleep` is optional
(core.cap.optional).

## `Stdio`

```w
pub Stdio :: enum {
    inherit     // the parent's stream
    null        // nothing: reads see the end, writes are discarded
    pipe        // a pipe to the parent, an `Fs` file of `Child`
}
```

What a child process's standard stream is connected to (`Command`).

## `Command`

```w
pub Command :: struct {
    pub path:   string      // the program; without a `/`, searched in PATH
    pub args:   []string    // its arguments (after the program name)
    pub env:    ?[]string   // its environment, `NAME=VALUE` entries; none: the parent's
    pub dir:    string      // its working directory; "": the parent's
    pub stdin:  Stdio
    pub stdout: Stdio
    pub stderr: Stdio
}
```

A program to run (`Process.spawn`): plain data.

## `Child`

```w
pub Child :: struct {
    pub pid:    int
    pub fs:     *Fs         // the Fs of its pipes (spec core.proc.spawn)
    pub stdin:  File        // write to it; close it to end the child's input
    pub stdout: File        // read from it
    pub stderr: File
}
```

A running child process (`Process.spawn`). Its pipes are files of fs,
the `Fs` of the `Process` that spawned it; a stream that is not `.pipe`
has handle 0.

## `ExitStatus`

```w
pub ExitStatus :: struct {
    pub code:   int         // the exit status, 0…255; -1 if a signal ended it
    pub signal: int         // the signal that ended it; 0 if it exited
}
```

How a child process ended (`Process.wait`).

## `ProcOp`

```w
pub ProcOp :: enum { spawn; wait }
```

The `Process` member that failed (spec core.proc.detail).

## `ProcDetail`

```w
pub ProcDetail :: struct {
    pub op:   ProcOp
    pub path: string     // the command's path; "" for wait
    pub os:   int        // implementation-defined OS error number; 0 if none
}
```

The detail of every fallible `Process` member (spec §10.5,
core.proc.detail), shown by `show_proc`.

## `Process`

```w
pub Process :: struct {
    pub data:  any
    pub env:   fn(data: any, name: string) -> ?string   // result valid for the whole run
    pub spawn: ?fn(data: any, cmd: Command) -> (Child, Error(ProcDetail))
    pub wait:  ?fn(data: any, c: Child) -> (ExitStatus, Error(ProcDetail))
}
```

The process: its environment and child processes. Programs call the
wrappers of `std/proc`; `spawn` and `wait` are optional
(core.cap.optional).

## `Random`

```w
pub Random :: struct {
    pub data: any
    // Fills all of buf with random bytes (the runtime's: from the system's
    // entropy source), or fails.
    pub fill: fn(data: any, buf: []u8) -> Error
}
```

A source of random bytes. Programs call the wrappers of `std/random`.

## `OutOfMemory`

```w
pub OutOfMemory      :: error "out of memory"
```

An allocation failed.

## `NotFound`

```w
pub NotFound         :: error "not found"
```

A file or other named object does not exist.

## `AlreadyExists`

```w
pub AlreadyExists    :: error "already exists"
```

An object that should be new exists.

## `PermissionDenied`

```w
pub PermissionDenied :: error "permission denied"
```

The system denies the access.

## `IsDirectory`

```w
pub IsDirectory      :: error "is a directory"
```

A file was expected and the path names a directory.

## `NotDirectory`

```w
pub NotDirectory     :: error "not a directory"
```

A directory was expected and the path names something else.

## `InvalidArgument`

```w
pub InvalidArgument  :: error "invalid argument"
```

An argument is malformed (a NUL byte in a path, a closed file).

## `InvalidUtf8`

```w
pub InvalidUtf8      :: error "invalid UTF-8"
```

Bytes that should be UTF-8 are not.

## `IoFailure`

```w
pub IoFailure        :: error "input/output failure"
```

Any other failure of the system.

## `Unsupported`

```w
pub Unsupported      :: error "operation not supported"
```

The capability does not provide the operation.

## `End`

```w
pub End               :: error "end of stream"
```

A pull API reached the clean end of its input.

## `UnexpectedEof`

```w
pub UnexpectedEof     :: error "unexpected end of input"
```

The input ended in the middle of an item.

## `InvalidData`

```w
pub InvalidData       :: error "invalid data"
```

The input is malformed.

## `LimitExceeded`

```w
pub LimitExceeded     :: error "limit exceeded"
```

The input exceeds a limit (a size, a depth, a count).

## `ChecksumMismatch`

```w
pub ChecksumMismatch  :: error "checksum mismatch"
```

A checksum of the input does not match its data.

## `Timeout`

```w
pub Timeout           :: error "timed out"
```

An operation took longer than its deadline.

## `WouldBlock`

```w
pub WouldBlock        :: error "operation would block"
```

A non-blocking operation could not proceed now.

## `ConnectionRefused`

```w
pub ConnectionRefused :: error "connection refused"
```

The peer refused a connection.

## `ConnectionReset`

```w
pub ConnectionReset   :: error "connection reset"
```

The peer reset a connection.

## `Closed`

```w
pub Closed            :: error "closed"
```

The object (a connection, a stream) is closed.

## `show_fs`

```w
pub show_fs :: fn(w: *Writer, err: Error, d: FsDetail) -> Error
```

Writes err and its detail to w as "OP PATH: MSG", for example
"open in.txt: not found" (`fs.show`, spec std.fs.show).

PATH and its space are left out when d.path is empty. No newline is
written, and d.os is not shown, so the text is the same on every backend.

## `show_proc`

```w
pub show_proc :: fn(w: *Writer, err: Error, d: ProcDetail) -> Error
```

Writes err and its detail to w as "OP PATH: MSG", for example
"spawn cc: not found" (`proc.show`, spec std.proc.show).

PATH and its space are left out when d.path is empty. No newline is
written, and d.os is not shown.

