// rules: test.leak.trap trap.path.test test.run.isolated
// kind: test
// a test that traps after allocating is not leak-checked; its report goes
// to standard output, and the next test runs (and is leak-checked)
mem :: import "std/mem"
test "traps after allocating" (sys: *System) {
    p, err := mem.new(sys.alloc, 3.5)
    assert(err != ok)
}
test "leaks" (sys: *System) {
    _, _ = mem.new(sys.alloc, 7)
}
