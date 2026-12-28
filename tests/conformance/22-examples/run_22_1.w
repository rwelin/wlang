// rules: conf.impl.accept
// kind: run
// example: 22_1.w
io :: import "std/io"

main :: fn(sys: *System) -> int {
    err := io.write_str(sys.stdout, "hello, world\n")
    if err != ok {
        return 1
    }
    return 0
}
