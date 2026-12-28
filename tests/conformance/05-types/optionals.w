// rules: type.opt.form type.opt.ops stmt.if.unwrap stmt.while.unwrap type.opt.wrap
// kind: run
fmt :: import "std/fmt"
Node :: struct { value: int; next: ?*Node }
find :: fn(xs: []int, v: int) -> ?int {
    for x, i in xs {
        if x == v { return i }
    }
    return none
}
main :: fn(sys: *System) -> int {
    w := sys.stdout
    xs := [5]int.{ 4, 8, 15, 16, 23 }
    if i := find(xs[..], 15) { _ = fmt.print(w, "15 at %\n", i) }
    r := find(xs[..], 42)
    _ = fmt.print(w, "% %\n", r == none, r != none)
    o: ?int = 7
    _ = fmt.print(w, "%\n", unwrap(o))
    o = none
    _ = fmt.print(w, "%\n", o == none)
    c := Node.{ value = 3 }
    b := Node.{ value = 2, next = &c }
    a := Node.{ value = 1, next = &b }
    cur: ?*Node = &a
    total := 0
    while n := cur {
        total += n.value
        cur = n.next
    }
    _ = fmt.print(w, "total %\n", total)
    s: ?string = "hi"
    if t := s { _ = fmt.print(w, "%\n", t) }
    s = none
    if t := s { _ = fmt.print(w, "bad %\n", t) } else { _ = fmt.print(w, "no string\n") }
    e: ?[]int = xs[1..3]
    if v := e { _ = fmt.print(w, "% %\n", len(v), v[1]) }
    f: ?fn(x: int) -> int = none
    _ = fmt.print(w, "%\n", f == none)
    return 0
}
