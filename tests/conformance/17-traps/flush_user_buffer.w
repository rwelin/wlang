// rules: trap.path.flush
// kind: trap
// on a trap the runtime flushes its own stdout, not a buffer the program
// holds: "runtime" appears, "buffered" does not
bufio :: import "std/bufio"
io    :: import "std/io"
main :: fn(sys: *System) -> int {
    buf: [64]u8
    out := bufio.output(sys.stdout, buf[..])
    _ = bufio.write_str(&out, "buffered\n")
    _ = io.write_str(sys.stdout, "runtime\n")
    x := 0
    return 10 / x
}
