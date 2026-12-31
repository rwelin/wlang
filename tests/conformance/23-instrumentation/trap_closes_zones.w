// rules: instr.zone.trap trap.path.report instr.prim.runtime
// kind: instr
// A trap closes the open zones; the summary follows the trap report
// (instr.zone.trap, trap.path.report).
fmt :: import "std/fmt"
prof :: import "std/prof"
work :: fn(x: int) -> int {
    @prof.zone("work") {
        @prof.count("work.calls")
        return 100 / x
    }
}
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "start\n")
    @prof.zone("main") {
        for i in 0..3 {
            _ = work(2 - i)
        }
    }
    return 0
}
