// std/fs (spec §18.4). STAGE-0 STUB.
core :: import "std/core"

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
    panic("std stub: fs.read_all")
}
pub write_all :: fn(f: *Fs, path: string, bytes: []u8) -> Error {
    panic("std stub: fs.write_all")
}
pub list_dir :: fn(f: *Fs, a: *Allocator, path: string) -> ([]string, Error) {
    return f.list_dir(f.data, a, path)
}
pub free_list :: fn(a: *Allocator, names: []string) {
    panic("std stub: fs.free_list")
}
