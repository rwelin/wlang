// rules: instr.count.value instr.prof.count
// kind: instr
// With --instrument=zones the @prof.count amount is evaluated: a trap in it
// is an ordinary trap (instr.count.value).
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
