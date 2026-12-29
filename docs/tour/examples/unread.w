io :: import "std/io"

main :: fn(sys: *System) -> int {
    err := io.write_str(sys.stdout, "hello\n")
    return 0
}
