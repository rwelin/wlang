// pointer-size benchmark: build a linked list, traverse it repeatedly
fmt :: import "std/fmt"
mem :: import "std/mem"
Node :: struct { value: int; next: ?*Node }

main :: fn(sys: *System) -> int {
    a := sys.alloc
    n := 1000000
    head: ?*Node = none
    for i in 0..n {
        p, err := mem.new(a, Node.{ value = i & 1023, next = head })
        if err != ok { return 1 }
        head = p
    }
    total := 0
    for round in 0..50 {
        cur := head
        while p := cur {
            total += p.value + round
            cur = p.next
        }
    }
    cur := head
    while p := cur {
        cur = p.next
        mem.free(a, p)
    }
    _ = fmt.print(sys.stdout, "%\n", total)
    return 0
}
