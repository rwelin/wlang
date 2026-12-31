# std/core

The capabilities of `System` and the core errors (spec §18.2,
§18.3). A capability is a struct of a `data: any` and function values;
the runtime builds the program's capabilities, and tests and tools may
build their own. Each capability has a module of wrapper functions
(`std/mem`, `std/io`, `std/fs`, `std/time`, `std/proc`) that programs
call instead of the members.

Errors: the codes here are shared by the whole library; modules
re-export the ones their APIs return (`fs.NotFound`).

Declarations: [`System`](#system) · [`ThreadPool`](#threadpool) · [`NoDetail`](#nodetail) · [`StaticId`](#staticid) · [`Allocator`](#allocator) · [`Reader`](#reader) · [`Writer`](#writer) · [`File`](#file) · [`OpenMode`](#openmode) · [`FsOp`](#fsop) · [`FsDetail`](#fsdetail) · [`Fs`](#fs) · [`Clock`](#clock) · [`Process`](#process) · [`OutOfMemory`](#outofmemory) · [`NotFound`](#notfound) · [`AlreadyExists`](#alreadyexists) · [`PermissionDenied`](#permissiondenied) · [`IsDirectory`](#isdirectory) · [`NotDirectory`](#notdirectory) · [`InvalidArgument`](#invalidargument) · [`InvalidUtf8`](#invalidutf8) · [`IoFailure`](#iofailure) · [`Unsupported`](#unsupported) · [`End`](#end) · [`UnexpectedEof`](#unexpectedeof) · [`InvalidData`](#invaliddata) · [`LimitExceeded`](#limitexceeded) · [`ChecksumMismatch`](#checksummismatch) · [`Timeout`](#timeout) · [`WouldBlock`](#wouldblock) · [`ConnectionRefused`](#connectionrefused) · [`ConnectionReset`](#connectionreset) · [`Closed`](#closed)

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
}
```

Everything a program may use, given to `main` (spec §18.2).

A program passes on only what each function needs. `random`, `threads`,
`net` and `ui` are [later].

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
    pub write:     fn(data: any, bytes: []u8) -> Error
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
pub FsOp     :: enum { open; close; read; write; size; remove; list_dir }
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

The detail of every fallible `Fs` member (spec §10.5, core.fs.detail).

## `Fs`

```w
pub Fs :: struct {
    pub data:     any
    pub open:     fn(data: any, path: string, mode: OpenMode) -> (File, Error(FsDetail))
    pub close:    fn(data: any, f: File) -> Error(FsDetail)
    pub read:     fn(data: any, f: File, buf: []u8) -> (n: int, err: Error(FsDetail))
    pub write:    fn(data: any, f: File, bytes: []u8) -> Error(FsDetail)
    pub size:     fn(data: any, f: File) -> (n: int, err: Error(FsDetail))
    pub remove:   fn(data: any, path: string) -> Error(FsDetail)
    pub list_dir: fn(data: any, a: *Allocator, path: string) -> ([]string, Error(FsDetail))
}
```

A file system. Every member fails as spec core.fs.errors says.

Programs call the wrappers of `std/fs`.

## `Clock`

```w
pub Clock :: struct {
    pub data:      any
    pub monotonic: fn(data: any) -> i64    // nanoseconds, arbitrary origin
    pub wall:      fn(data: any) -> i64    // nanoseconds since 1970-01-01T00:00:00Z
}
```

A clock. Programs call the wrappers of `std/time`.

## `Process`

```w
pub Process :: struct {
    pub data: any
    pub env:  fn(data: any, name: string) -> ?string   // result valid for the whole run
}
```

The process's environment. Programs call the wrappers of `std/proc`.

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

