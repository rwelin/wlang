// rules: macro.splice.category stmt.else.error stmt.else.scope
// kind: run
// A quoted statement with an else clause, its declared name unquoted, is
// spliced by a statement macro; the clause's own name is hygienic.
fmt :: import "std/fmt"

Bad :: error "bad"

f :: fn(a: int) -> (int, Error) {
    if a > 2 { return _, Bad }
    return a * 10, ok
}

// declares x := f(n), returning the error's name from the caller on failure
get :: fn(x: code, n: code) -> code {
    return #quote {
        $(x) := f($(n)) else e { return error_name(e) }
    }
}

run :: fn(k: int) -> string {
    e := "outer"
    @get(v, k)
    _ = v + 1
    return e
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% %\n", run(1), run(5))
    return 0
}
