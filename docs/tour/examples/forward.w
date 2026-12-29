fs :: import "std/fs"
str :: import "std/str"

// A detail can't be dropped by accident: forwarding a call is only
// allowed when the detail types match (or one side has none).
read_text :: fn(sys: *System, path: string) -> ([]u8, Error(fs.Detail)) {
    return fs.read_all(sys.fs, sys.alloc, path)     // same detail: forwarded
}

check_utf8 :: fn(sys: *System, b: []u8) -> (string, Error(fs.Detail)) {
    return str.from_bytes(sys.alloc, b)             // Utf8Detail is not fs.Detail
}
