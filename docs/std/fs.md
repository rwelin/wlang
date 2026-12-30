# std/fs

Files and directories (spec §18.4), through the `Fs` capability
(`sys.fs`). The members' wrappers (`open`, `read`, …) return the
capability's detail; `read_all` and `write_all` do a whole file at once.

Errors: every function fails as spec core.fs.errors says (`NotFound`,
`PermissionDenied`, …), with a `Detail` naming the operation and the
path; `show` prints it.

Declarations: [`Fs`](#fs) · [`File`](#file) · [`OpenMode`](#openmode) · [`Detail`](#detail) · [`Op`](#op) · [`NotFound`](#notfound-notdirectory-isdirectory-permissiondenied-invalidargument-outofmemory-iofailure) · [`NotDirectory`](#notfound-notdirectory-isdirectory-permissiondenied-invalidargument-outofmemory-iofailure) · [`IsDirectory`](#notfound-notdirectory-isdirectory-permissiondenied-invalidargument-outofmemory-iofailure) · [`PermissionDenied`](#notfound-notdirectory-isdirectory-permissiondenied-invalidargument-outofmemory-iofailure) · [`InvalidArgument`](#notfound-notdirectory-isdirectory-permissiondenied-invalidargument-outofmemory-iofailure) · [`OutOfMemory`](#notfound-notdirectory-isdirectory-permissiondenied-invalidargument-outofmemory-iofailure) · [`IoFailure`](#notfound-notdirectory-isdirectory-permissiondenied-invalidargument-outofmemory-iofailure) · [`Unsupported`](#unsupported) · [`open`](#open) · [`close`](#close) · [`read`](#read) · [`write`](#write) · [`size`](#size) · [`remove`](#remove) · [`read_all`](#read_all) · [`write_all`](#write_all) · [`list_dir`](#list_dir) · [`show`](#show) · [`free_list`](#free_list) · [`unsupported`](#unsupported-1)

## `Fs`

```w
pub Fs       :: core.Fs
```

The file system capability (`core.Fs`).

## `File`

```w
pub File     :: core.File
```

An open file.

## `OpenMode`

```w
pub OpenMode :: core.OpenMode
```

How `open` opens a file.

## `Detail`

```w
pub Detail   :: core.FsDetail
```

What failed and where: the operation, the path and the OS error.

## `Op`

```w
pub Op       :: core.FsOp
```

The operation of a `Detail`.

## `NotFound`, `NotDirectory`, `IsDirectory`, `PermissionDenied`, `InvalidArgument`, `OutOfMemory`, `IoFailure`

```w
pub NotFound         :: core.NotFound
pub NotDirectory     :: core.NotDirectory
pub IsDirectory      :: core.IsDirectory
pub PermissionDenied :: core.PermissionDenied
pub InvalidArgument  :: core.InvalidArgument
pub OutOfMemory      :: core.OutOfMemory
pub IoFailure        :: core.IoFailure
```

The errors of spec core.fs.errors.

## `Unsupported`

```w
pub Unsupported      :: core.Unsupported
```

The error of `unsupported`'s members.

## `open`

```w
pub open :: fn(f: *Fs, path: string, mode: OpenMode) -> (File, Error(Detail))
```

Opens the file at path in the given mode.

Close the file with `close`.

## `close`

```w
pub close :: fn(f: *Fs, file: File) -> Error(Detail)
```

Closes file, which must not be used afterwards.

## `read`

```w
pub read :: fn(f: *Fs, file: File, buf: []u8) -> (n: int, err: Error(Detail))
```

Reads up to len(buf) bytes of file into buf and returns their count;
0 at the end of the file.

## `write`

```w
pub write :: fn(f: *Fs, file: File, bytes: []u8) -> Error(Detail)
```

Writes all of bytes to file, or fails.

## `size`

```w
pub size :: fn(f: *Fs, file: File) -> (n: int, err: Error(Detail))
```

Returns the size of file in bytes.

## `remove`

```w
pub remove :: fn(f: *Fs, path: string) -> Error(Detail)
```

Removes the file or empty directory at path.

## `read_all`

```w
pub read_all :: fn(f: *Fs, a: *Allocator, path: string) -> ([]u8, Error(Detail))
```

Returns the whole contents of the file at path, in a new allocation
from a.

Free the result with `mem.free_slice`. Errors: those of `open`, `size`
and `read`, with `op` the step that failed (spec std.fs.detail); a
failed allocation and a file that ends early report `.read`.

## `write_all`

```w
pub write_all :: fn(f: *Fs, path: string, bytes: []u8) -> Error(Detail)
```

Creates or truncates the file at path and writes bytes to it.

Errors: those of `open`, `write` and `close`, with `op` the step that
failed (spec std.fs.detail).

## `list_dir`

```w
pub list_dir :: fn(f: *Fs, a: *Allocator, path: string) -> ([]string, Error(Detail))
```

Returns the names of the entries of the directory at path, in a new
allocation from a.

Free the result with `free_list`.

Example:

```w
names, err := fs.list_dir(sys.fs, sys.alloc, ".")
assert(err == ok)
defer fs.free_list(sys.alloc, names)
for name in names { assert(len(name) > 0) }
```

## `show`

```w
pub show :: fn(w: *Writer, err: Error, d: Detail) -> Error
```

Writes err and its detail to w as "OP PATH: MSG", for example
"open in.txt: not found" (spec std.fs.show).

PATH and its space are left out when d.path is empty. No newline is
written, and d.os is not shown, so the text is the same on every backend.

Example:

```w
_, err, d := fs.read_all(sys.fs, sys.alloc, "no/such/file.txt")
assert(err == fs.NotFound && d.op == .open)
_ = fs.show(sys.stderr, err, d)     // open no/such/file.txt: not found
```

## `free_list`

```w
pub free_list :: fn(a: *Allocator, names: []string)
```

Frees names, a result of `list_dir` from a, and every name in it.

## `unsupported`

```w
pub unsupported :: fn(data: any) -> Fs
```

Returns an Fs whose members all fail with `Unsupported`; data is its
`data` (std.cap.unsupported).

Fakes start from it and replace the members they implement.

Example:

```w
// A fake file system with one file, built from fs.unsupported.
Fake :: struct { opens: int }

fake_open :: fn(data: any, path: string, mode: fs.OpenMode) -> (fs.File, Error(fs.Detail)) {
    if path != "a.txt" { return _, fs.NotFound, fs.Detail.{ op = .open, path = path } }
    from_any(Fake, data).opens += 1
    return fs.File.{ handle = 1 }, ok
}

state := Fake.{}
f := fs.unsupported(to_any(&state))
f.open = fake_open
file, err := fs.open(&f, "a.txt", .read)
assert(err == ok && state.opens == 1)
_, err2 := fs.size(&f, file)
assert(err2 == fs.Unsupported)
```

