// rules: macro.hyg.hidden macro.hyg.resolve macro.hyg.unique
// kind: run
// A quote's module-scope helper is a hidden declaration of each
// expansion: two expansions do not conflict, and each one's code refers
// to its own helper.
fmt :: import "std/fmt"
counter :: fn(name: code, v: code) -> code {
    return #quote {
        base :: $(v)
        $(name) :: fn() -> int { return base * 10 }
    }
}
@counter(tens, 1)
@counter(twenties, 2)
base :: 7
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % %\n", tens(), twenties(), base)
    return 0
}
