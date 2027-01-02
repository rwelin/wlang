// rules: conf.impl.accept
// kind: run
io :: import "std/io"

main :: fn(sys: *System) -> int {
    err := io.write_str(sys.stdout, "hello, world\n")
    if err != ok {
        return 1
    }
    return 0
}
