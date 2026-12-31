// rules: instr.out.when instr.zone.trap
// kind: instr
// cmd: test
// Instrumentation under w test: zones of all tests are summed; a trapping
// test's zones are closed by the trap.
prof :: import "std/prof"
sq :: fn(x: int) -> int {
    @prof.zone("sq") {
        @prof.count("sq.arg", x)
        return x * x
    }
}
test "one" { assert(sq(3) == 9) }
test "two" {
    @prof.zone("two") {
        assert(sq(2) == 5)
    }
}
test "three" { assert(sq(-1) == 1) }
