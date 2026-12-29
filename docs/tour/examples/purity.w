io :: import "std/io"

log :: fn(w: *io.Writer, s: string) -> bool {
    return io.write_str(w, s) == ok
}

main :: fn(sys: *System) -> int {
    assert(log(sys.stdout, "checking\n"))
    return 0
}
