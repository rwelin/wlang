// spec 22.1 Hello, world [v0] (extracted verbatim)
io :: import "std/io"

main :: fn(sys: *System) -> int {
    err := io.write_str(sys.stdout, "hello, world\n")
    if err != ok {
        return 1
    }
    return 0
}
