// rules: entry.main.exit_flush
// kind: run
// stdout: full
// A failed flush of stdout at exit is reported, and a non-zero status from
// main is kept.
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "hello\n")
    return 3
}
