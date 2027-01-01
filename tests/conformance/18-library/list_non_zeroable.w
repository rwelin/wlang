// rules: std.list.any_type
// kind: run
// A list of a non-zeroable element type (a struct with a pointer field).
list :: import "std/list"
fmt :: import "std/fmt"
S :: struct { a: *Allocator; n: int }
main :: fn(sys: *System) -> int {
    l: list.List(S) = list.init(sys.alloc)
    _ = list.push(&l, S.{ a = sys.alloc, n = 1 })
    _ = list.insert(&l, 0, S.{ a = sys.alloc, n = 2 })
    x := list.get(&l, 1)
    w := list.last(&l)
    list.set(&l, 0, S.{ a = sys.alloc, n = 3 })
    y := list.remove_at(&l, 0)
    z := list.pop(&l)
    _ = fmt.print(sys.stdout, "% % % % %\n", x.n, w.n, y.n, z.n, list.count(&l))
    list.release(&l)
    return 0
}
