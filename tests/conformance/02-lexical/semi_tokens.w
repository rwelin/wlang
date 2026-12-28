// rules: lex.semi.insert lex.semi.only
// kind: run
// every token class that ends a statement at a line end
fmt :: import "std/fmt"
P :: struct { x: int }
get :: fn(p: *P) -> int {
    return p.*.x
}
noop :: fn() {
    return
}
main :: fn(sys: *System) -> int {
    p := P.{ x = 1 }
    a := p.x
    b := 2
    c := 3.5
    d := 'd'
    e := "e"
    f := true
    g := false
    h : ?int = none
    i := get(&p)
    j := [2]int.{ 1, 2 }
    k := j[1]
    q := &p
    l := q.*
    for t in 0..3 {
        if t == 1 {
            continue
        }
        if t == 2 {
            break
        }
    }
    noop()
    _ = fmt.print(sys.stdout, "% % % % % % % % % % % %\n", a, b, c, d, e, f, g, h == none, i, k, l.x, len(j))
    return 0
}
