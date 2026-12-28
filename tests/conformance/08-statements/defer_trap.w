// rules: stmt.defer.trap trap.path.no_unwind trap.path.flush trap.exit.status trap.path.runtime obs.behaviour.def
// kind: trap
io :: import "std/io"
main :: fn(sys: *System) -> int {
    defer _ = io.write_str(sys.stdout, "deferred\n")
    _ = io.write_str(sys.stdout, "before\n")
    x := 0
    return 10 / x
}
