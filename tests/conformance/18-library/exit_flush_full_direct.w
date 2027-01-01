// rules: entry.main.exit_flush
// kind: run
// stdout: full
// A write too large for the runtime's buffer reaches the system at once, so
// the program sees its failure; the runtime still reports it at exit.
io :: import "std/io"
main :: fn(sys: *System) -> int {
    big: [100000]u8
    if io.write(sys.stdout, big[..]) == ok { return 9 }
    return 4
}
