# std/fs

Files and directories (spec §18.4), through the `Fs` capability
(`sys.fs`). The members' wrappers (`open`, `read`, …) return the
capability's detail; `read_all`, `write_all`, `read_text` and
`copy_file` do a whole file at once, and `mkdir_all`, `remove_all` and
`temp_dir` a directory tree. `stat`, `mkdir` and `rename` are optional
members: their wrappers fail with `Unsupported` when an `Fs` has none.

Errors: every function fails as spec core.fs.errors says (`NotFound`,
`PermissionDenied`, …), with a `Detail` naming the operation and the
path; `show` prints it.

Declarations: [`Fs`](#fs) · [`File`](#file) · [`OpenMode`](#openmode) · [`Detail`](#detail) · [`Op`](#op) · [`FileKind`](#filekind) · [`FileInfo`](#fileinfo) · [`Random`](#random) · [`NotFound`](#notfound-notdirectory-isdirectory-permissiondenied-invalidargument-iofailure-alreadyexists-invalidutf8) · [`NotDirectory`](#notfound-notdirectory-isdirectory-permissiondenied-invalidargument-iofailure-alreadyexists-invalidutf8) · [`IsDirectory`](#notfound-notdirectory-isdirectory-permissiondenied-invalidargument-iofailure-alreadyexists-invalidutf8) · [`PermissionDenied`](#notfound-notdirectory-isdirectory-permissiondenied-invalidargument-iofailure-alreadyexists-invalidutf8) · [`InvalidArgument`](#notfound-notdirectory-isdirectory-permissiondenied-invalidargument-iofailure-alreadyexists-invalidutf8) · [`IoFailure`](#notfound-notdirectory-isdirectory-permissiondenied-invalidargument-iofailure-alreadyexists-invalidutf8) · [`AlreadyExists`](#notfound-notdirectory-isdirectory-permissiondenied-invalidargument-iofailure-alreadyexists-invalidutf8) · [`InvalidUtf8`](#notfound-notdirectory-isdirectory-permissiondenied-invalidargument-iofailure-alreadyexists-invalidutf8) · [`Unsupported`](#unsupported) · [`Writer`](#writer) · [`open`](#open) · [`close`](#close) · [`read`](#read) · [`write`](#write) · [`size`](#size) · [`remove`](#remove) · [`stat`](#stat) · [`mkdir`](#mkdir) · [`rename`](#rename) · [`exists`](#exists) · [`read_all`](#read_all) · [`write_all`](#write_all) · [`read_text`](#read_text) · [`copy_file`](#copy_file) · [`mkdir_all`](#mkdir_all) · [`remove_all`](#remove_all) · [`temp_dir`](#temp_dir) · [`list_dir`](#list_dir) · [`show`](#show) · [`free_list`](#free_list) · [`unsupported`](#unsupported-1)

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

## `FileKind`

```w
pub FileKind :: core.FileKind
```

What a path names.

## `FileInfo`

```w
pub FileInfo :: core.FileInfo
```

What `stat` reports.

## `Random`

```w
pub Random   :: core.Random
```

A source of random bytes (`temp_dir`).

## `NotFound`, `NotDirectory`, `IsDirectory`, `PermissionDenied`, `InvalidArgument`, `IoFailure`, `AlreadyExists`, `InvalidUtf8`

```w
pub NotFound         :: core.NotFound
pub NotDirectory     :: core.NotDirectory
pub IsDirectory      :: core.IsDirectory
pub PermissionDenied :: core.PermissionDenied
pub InvalidArgument  :: core.InvalidArgument
pub IoFailure        :: core.IoFailure
pub AlreadyExists    :: core.AlreadyExists
pub InvalidUtf8      :: core.InvalidUtf8
```

The errors of spec core.fs.errors (and `mem.OutOfMemory`).

## `Unsupported`

```w
pub Unsupported      :: core.Unsupported
```

The error of `unsupported`'s members, and of an absent optional member.

## `Writer`

```w
pub Writer   :: core.Writer
```

A sink of bytes (`core.Writer`), for `show`.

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
pub write :: fn(f: *Fs, file: File, data: []u8) -> Error(Detail)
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

## `stat`

```w
pub stat :: fn(f: *Fs, path: string) -> (FileInfo, Error(Detail))
```

Returns what path names: its kind, size and modification time.

Errors: `Unsupported` if f has no `stat`.

## `mkdir`

```w
pub mkdir :: fn(f: *Fs, path: string) -> Error(Detail)
```

Creates the directory path; its parent must exist.

Errors: `AlreadyExists` if path exists; `Unsupported` if f has no `mkdir`.

## `rename`

```w
pub rename :: fn(f: *Fs, from: string, to: string) -> Error(Detail)
```

Renames from to to, replacing a file at to.

The detail's path is from. Errors: `Unsupported` if f has no `rename`.

## `exists`

```w
pub exists :: fn(f: *Fs, path: string) -> bool
```

Returns whether path names something (`stat` succeeds).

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
pub write_all :: fn(f: *Fs, path: string, data: []u8) -> Error(Detail)
```

Creates or truncates the file at path and writes bytes to it.

Errors: those of `open`, `write` and `close`, with `op` the step that
failed (spec std.fs.detail).

## `read_text`

```w
pub read_text :: fn(f: *Fs, a: *Allocator, path: string) -> (string, Error(Detail))
```

Returns the contents of the file at path as a string, in a new
allocation from a.

Free it with `str.free`. Errors: those of `read_all`, and `InvalidUtf8`
(op `.read`) if the contents are not UTF-8.

## `copy_file`

```w
pub copy_file :: fn(f: *Fs, from: string, to: string, buf: []u8) -> Error(Detail)
    requires len(buf) > 0
```

Copies the file from to to (created or truncated), through buf.

Errors: those of `open`, `read`, `write` and `close`, with the step's
path (from for open and read, to for the rest).

## `mkdir_all`

```w
pub mkdir_all :: fn(f: *Fs, path: string) -> Error(Detail)
```

Creates the directory path and every missing directory above it;
nothing if it exists already.

Errors: those of `mkdir`, and `NotDirectory` (op `.mkdir`) if path or a
directory above it names something else.

## `remove_all`

```w
pub remove_all :: fn(f: *Fs, a: *Allocator, path: string) -> Error(Detail)
```

Removes path: a file, a symbolic link (not what it points to), or a
directory and everything in it. A path that does not exist is not an
error.

It calls `remove` first, and lists path only when that fails with an
error other than `PermissionDenied` and `stat` reports a directory
(spec std.fs.remove_all): `remove` unlinks a link without following it,
`stat` follows it. a holds the names and paths it lists while it works,
freed before it returns. Errors: those of `remove`, `stat` and
`list_dir`, for the path that failed (a view into a's memory is not
kept: the detail's path is path when a nested one fails).

## `temp_dir`

```w
pub temp_dir :: fn(f: *Fs, r: *Random, a: *Allocator, parent: string) -> (string, Error(Detail))
```

Creates a new, empty directory in parent with a random name
(`w-` and 16 hexadecimal digits from r) and returns its path, in a new
allocation from a.

Free the path with `str.free`; remove the directory with `remove_all`.
Errors: those of `mkdir`, and of r (op `.mkdir`, path parent).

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
"open in.txt: not found" (spec std.fs.show; `core.show_fs`, the
formatter that `errors.show` uses for this detail).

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

