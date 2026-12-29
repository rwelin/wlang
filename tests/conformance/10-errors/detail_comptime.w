// rules: err.detail.bind err.detail.value ct.where.any_fn
// kind: run
// a function with a detail evaluated at compile time gives the same detail
fmt :: import "std/fmt"
Bad :: error "bad"
D :: struct { pub at: int; pub what: string }
find :: fn(s: string, c: rune) -> (int, Error(D)) {
    i := 0
    for x in s {
        if x == c { return i, ok }
        i += 1
    }
    return _, Bad, D.{ at = i, what = "missing" }
}
at_ct :: fn(s: string, c: rune) -> D {
    _, _, d := find(s, c)
    return d
}
K :: #run at_ct("abc", 'z')
K2 :: #run at_ct("abc", 'b')
main :: fn(sys: *System) -> int {
    r := at_ct("abc", 'z')
    _ = fmt.print(sys.stdout, "% % % %\n", K.at, K.what, r.at, r.what)
    _ = fmt.print(sys.stdout, "% \"%\"\n", K2.at, K2.what)
    return 0
}
