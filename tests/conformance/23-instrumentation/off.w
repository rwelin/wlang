// rules: instr.off.nothing instr.prof.zone instr.prof.count
// kind: run
// Without --instrument, @prof.zone is its block and @prof.count does
// nothing: its amount is not evaluated (instr.off.nothing).
fmt :: import "std/fmt"
prof :: import "std/prof"
main :: fn(sys: *System) -> int {
    zero := 0
    @prof.zone("z") {
        @prof.count("c", 1 / zero)
        _ = fmt.print(sys.stdout, "ran\n")
    }
    return 0
}
