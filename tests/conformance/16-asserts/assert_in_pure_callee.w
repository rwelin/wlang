// rules: instr.effect.none fn.pure.instr instr.zone.block
// kind: run
// zones do not make a function impure and are ordinary blocks for defer,
// break and continue
fmt :: import "std/fmt"
sum :: fn(n: int) -> int {
    t := 0
    for i in 0..n {
        #zone "body" {
            defer t += 1
            if i == 1 { continue }
            if i == 3 { break }
            t += 10
        }
    }
    return t
}
main :: fn(sys: *System) -> int {
    assert(sum(5) == 24)
    _ = fmt.print(sys.stdout, "%\n", sum(5))
    return 0
}
