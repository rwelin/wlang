// rules: entry.main.exit_flush
// kind: run
// stdout: full
// Every write of stdout fails (/dev/full), but the runtime buffers them, so
// the program's own check sees none; at exit the runtime reports the failed
// flush on stderr and turns main's status 0 into 1.
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    o := fmt.out(sys.stdout)
    fmt.put(&o, "hello %\n", 1)
    if fmt.out_error(&o) != ok { return 7 }
    return 0
}
