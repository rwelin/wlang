// std/fs (spec §18.4).
core :: import "std/core"
raw :: import "std/raw"
str :: import "std/str"

pub Fs       :: core.Fs
pub File     :: core.File
pub OpenMode :: core.OpenMode
pub NotFound :: core.NotFound

pub open :: fn(f: *Fs, path: string, mode: OpenMode) -> (File, Error) {
    return f.open(f.data, path, mode)
}
pub close :: fn(f: *Fs, file: File) -> Error {
    return f.close(f.data, file)
}
pub read :: fn(f: *Fs, file: File, buf: []u8) -> (n: int, err: Error) {
    return f.read(f.data, file, buf)
}
pub write :: fn(f: *Fs, file: File, bytes: []u8) -> Error {
    return f.write(f.data, file, bytes)
}
pub read_all :: fn(f: *Fs, a: *Allocator, path: string) -> ([]u8, Error) {
    file, err := open(f, path, .read)
    if err != ok { return _, err }
    defer _ = close(f, file)
    n, err2 := f.size(f.data, file)
    if err2 != ok { return _, err2 }
    empty: []u8
    if n == 0 { return empty, ok }
    blk := raw.Block.{}
    unsafe {
        blk, err = a.alloc(a.data, n, 1)
    }
    if err != ok { return _, err }
    buf: []u8
    unsafe { buf = raw.make_slice(u8, blk, n) }
    got := 0
    while got < n {
        k, e := read(f, file, buf[got..])
        if e != ok || k == 0 {
            unsafe { a.free(a.data, blk) }
            if e != ok { return _, e }
            return _, core.IoFailure
        }
        got += k
    }
    return buf, ok
}
pub write_all :: fn(f: *Fs, path: string, bytes: []u8) -> Error {
    file, err := open(f, path, .write_create)
    if err != ok { return err }
    err = write(f, file, bytes)
    cerr := close(f, file)
    if err != ok { return err }
    return cerr
}
pub list_dir :: fn(f: *Fs, a: *Allocator, path: string) -> ([]string, Error) {
    return f.list_dir(f.data, a, path)
}
pub free_list :: fn(a: *Allocator, names: []string) {
    for name in names { str.free(a, name) }
    if len(names) > 0 {
        unsafe { a.free(a.data, raw.slice_block(names)) }
    }
}
