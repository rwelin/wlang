fmt :: import "std/fmt"

Node :: struct { value: int; next: ?*Node }

main :: fn(sys: *System) -> int {
    c := Node.{ value = 3 }                 // next is zero: none
    b := Node.{ value = 2, next = &c }
    a := Node.{ value = 1, next = &b }
    cur : ?*Node = &a
    while n := cur {
        _ = fmt.print(sys.stdout, "% ", n.value)
        cur = n.next
    }
    _ = fmt.print(sys.stdout, "\n%\n", unwrap(c.next).value)
    return 0
}
