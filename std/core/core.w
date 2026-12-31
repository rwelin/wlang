// std/core: the capabilities of `System` and the core errors (spec §18.2,
// §18.3). A capability is a struct of a `data: any` and function values;
// the runtime builds the program's capabilities, and tests and tools may
// build their own. Each capability has a module of wrapper functions
// (`std/mem`, `std/io`, `std/fs`, `std/time`, `std/proc`) that programs
// call instead of the members.
//
// Errors: the codes here are shared by the whole library; modules
// re-export the ones their APIs return (`fs.NotFound`).
raw :: import "std/raw"

// Everything a program may use, given to `main` (spec §18.2).
//
// A program passes on only what each function needs. `random`, `threads`,
// `net` and `ui` are [later].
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

// [later] The System's thread pool (spec §15, std.thread.pool); a stub.
pub ThreadPool :: struct {
    workers: int
}

// The detail type of a function whose last result is a plain `Error`
// (spec §10.5, err.detail.form); also a universe alias.
pub NoDetail :: struct {}

// The id of a key of a static registry (spec §13.11, ct.registry.opaque):
// `static_id(R, "key")`; also a universe alias. Ids compare with `==`
// and `!=`; `static_key(id)` is the key. The representation is internal.
pub StaticId :: struct {
    id: u32
}

// An allocator (spec §14.8): blocks of memory with checked headers.
//
// Programs allocate through `std/mem` (`mem.new`, `mem.make`), not
// through the members.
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

// A source of bytes.
pub Reader :: struct {
    pub data: any
    // Reads up to len(buf) bytes into buf; 0 at the end of the stream.
    pub read: fn(data: any, buf: []u8) -> (n: int, err: Error)
}

// A sink of bytes.
pub Writer :: struct {
    pub data:      any
    // Writes all of bytes, or fails.
    pub write:     fn(data: any, bytes: []u8) -> Error
    // Writes all of s, or fails (core.writer.str).
    pub write_str: fn(data: any, s: string) -> Error
}

// An open file of an `Fs`.
pub File     :: struct { pub handle: u64 }

// How `Fs.open` opens a file (spec core.fs.modes): write_executable is
// write_create, and the file becomes executable (core.fs.executable).
pub OpenMode :: enum { read; write_create; append; write_executable }

// The `Fs` member that failed (spec core.fs.detail).
pub FsOp     :: enum { open; close; read; write; size; remove; list_dir }

// The detail of every fallible `Fs` member (spec §10.5, core.fs.detail).
pub FsDetail :: struct {
    pub op:   FsOp
    pub path: string     // the path argument; "" for the handle-based members
    pub os:   int        // implementation-defined OS error number; 0 if none
}

// A file system. Every member fails as spec core.fs.errors says.
//
// Programs call the wrappers of `std/fs`.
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

// A clock. Programs call the wrappers of `std/time`.
pub Clock :: struct {
    pub data:      any
    pub monotonic: fn(data: any) -> i64    // nanoseconds, arbitrary origin
    pub wall:      fn(data: any) -> i64    // nanoseconds since 1970-01-01T00:00:00Z
}

// The process's environment. Programs call the wrappers of `std/proc`.
pub Process :: struct {
    pub data: any
    pub env:  fn(data: any, name: string) -> ?string   // result valid for the whole run
}

// An allocation failed.
pub OutOfMemory      :: error "out of memory"
// A file or other named object does not exist.
pub NotFound         :: error "not found"
// An object that should be new exists.
pub AlreadyExists    :: error "already exists"
// The system denies the access.
pub PermissionDenied :: error "permission denied"
// A file was expected and the path names a directory.
pub IsDirectory      :: error "is a directory"
// A directory was expected and the path names something else.
pub NotDirectory     :: error "not a directory"
// An argument is malformed (a NUL byte in a path, a closed file).
pub InvalidArgument  :: error "invalid argument"
// Bytes that should be UTF-8 are not.
pub InvalidUtf8      :: error "invalid UTF-8"
// Any other failure of the system.
pub IoFailure        :: error "input/output failure"
// The capability does not provide the operation.
pub Unsupported      :: error "operation not supported"

// A pull API reached the clean end of its input.
pub End               :: error "end of stream"
// The input ended in the middle of an item.
pub UnexpectedEof     :: error "unexpected end of input"
// The input is malformed.
pub InvalidData       :: error "invalid data"
// The input exceeds a limit (a size, a depth, a count).
pub LimitExceeded     :: error "limit exceeded"
// A checksum of the input does not match its data.
pub ChecksumMismatch  :: error "checksum mismatch"
// An operation took longer than its deadline.
pub Timeout           :: error "timed out"
// A non-blocking operation could not proceed now.
pub WouldBlock        :: error "operation would block"
// The peer refused a connection.
pub ConnectionRefused :: error "connection refused"
// The peer reset a connection.
pub ConnectionReset   :: error "connection reset"
// The object (a connection, a stream) is closed.
pub Closed            :: error "closed"
