// rules: instr.zone.trap trap.path.report
// kind: instr
// A trap closes the open zones; the summary follows the trap report
// (instr.zone.trap, trap.path.report).
fmt :: import "std/fmt"
work :: fn(x: int) -> int {
    #zone "work" {
        #count "work.calls"
        return 100 / x
    }
}
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "start\n")
    #zone "main" {
        for i in 0..3 {
            _ = work(2 - i)
        }
    }
    return 0
}
