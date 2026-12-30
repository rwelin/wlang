// std/core — capability types and the core errors (spec §18.2, §18.3).
// The capability types are implemented by the host (w run, w test) or by W code.
raw :: import "std/raw"

pub System :: struct {
    pub args:    []string       // program arguments; args[0] is the program path
    pub alloc:   *Allocator     // general-purpose heap
    pub stdin:   *Reader
    pub stdout:  *Writer
    pub stderr:  *Writer
    pub fs:      *Fs
    pub clock:   *Clock
    pub process: *Process
    // [later] random, threads, net, ui
}

// [later] The System's thread pool (spec §15, std.thread.pool); a stub.
pub ThreadPool :: struct {
    workers: int
}

// The detail type of a function whose last result is a plain `Error`
// (spec §10.5, err.detail.form); also a universe alias.
pub NoDetail :: struct {}

pub Allocator :: struct {
    pub data:  any
    pub alloc: unsafe fn(data: any, size: int, align: int) -> (raw.Block, Error)
    pub free:  unsafe fn(data: any, block: raw.Block)
    // Optional (core.alloc.resize): grows or shrinks block to new_size bytes
    // in place; false if it cannot (block is then unchanged).
    pub resize: ?unsafe fn(data: any, block: raw.Block, new_size: int) -> bool
}

pub Reader :: struct {
    pub data: any
    pub read: fn(data: any, buf: []u8) -> (n: int, err: Error)
}

pub Writer :: struct {
    pub data:      any
    pub write:     fn(data: any, bytes: []u8) -> Error
    pub write_str: fn(data: any, s: string) -> Error
}

pub File     :: struct { pub handle: u64 }
// write_executable is write_create, and the file becomes executable
// (spec core.fs.executable).
pub OpenMode :: enum { read; write_create; append; write_executable }

// The detail of every fallible Fs member (spec §10.5, core.fs.detail).
pub FsOp     :: enum { open; close; read; write; size; remove; list_dir }
pub FsDetail :: struct {
    pub op:   FsOp
    pub path: string     // the path argument; "" for the handle-based members
    pub os:   int        // implementation-defined OS error number; 0 if none
}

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

pub Clock :: struct {
    pub data:      any
    pub monotonic: fn(data: any) -> i64
    pub wall:      fn(data: any) -> i64
}

pub Process :: struct {
    pub data: any
    pub env:  fn(data: any, name: string) -> ?string
}

pub OutOfMemory      :: error "out of memory"
pub NotFound         :: error "not found"
pub AlreadyExists    :: error "already exists"
pub PermissionDenied :: error "permission denied"
pub IsDirectory      :: error "is a directory"
pub NotDirectory     :: error "not a directory"
pub InvalidArgument  :: error "invalid argument"
pub InvalidUtf8      :: error "invalid UTF-8"
pub IoFailure        :: error "input/output failure"
pub Unsupported      :: error "operation not supported"
