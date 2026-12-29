// rules: err.detail.unobservable fn.pure.local fn.contract.pure
// kind: run
// producing a detail is not a write: a function returning a detail stays
// pure and may be called from contracts
fmt :: import "std/fmt"
Bad :: error "bad"
D :: struct { pub at: int }
first_space :: fn(s: string) -> Error(D) {
    i := 0
    for c in s {
        if c == ' ' { return Bad, D.{ at = i } }
        i += 1
    }
    return ok
}
no_space :: fn(s: string) -> bool {
    err, d := first_space(s)
    return err == ok && d.at == 0
}
word :: fn(s: string) -> int
    requires no_space(s)
{
    return len(s)
}
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n", word("hello"))
    return 0
}
