// rules: instr.count.value
// kind: instr
// With --instrument=zones the #count amount is evaluated: a trap in it is an
// ordinary trap (instr.count.value).
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    zero := 0
    #zone "z" {
        #count "c", 1 / zero
        _ = fmt.print(sys.stdout, "ran\n")
    }
    return 0
}
