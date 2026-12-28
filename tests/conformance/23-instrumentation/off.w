// rules: instr.off.nothing
// kind: run
// Without --instrument, #zone is its block and #count does nothing: its
// amount is not evaluated (instr.off.nothing).
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    zero := 0
    #zone "z" {
        #count "c", 1 / zero
        _ = fmt.print(sys.stdout, "ran\n")
    }
    return 0
}
