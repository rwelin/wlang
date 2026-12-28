// rules: entry.main.sig std.core.api
// kind: run
io :: import "std/io"
main :: fn(sys: *System) -> int {
    _ = io.write_str(sys.stdout, "hello, world\n")
    return 0
}
