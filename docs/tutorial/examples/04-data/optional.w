fmt :: import "std/fmt"

// The index of the first x in xs, or none.
index_of :: fn(xs: []int, x: int) -> ?int {
    for v, i in xs {
        if v == x {
            return i
        }
    }
    return none
}

Node :: struct {
    value: int
    next:  ?*Node        // a pointer that may be absent
}

main :: fn(sys: *System) -> int {
    out := sys.stdout
    primes := [_]int.{ 2, 3, 5, 7, 11 }
    if i := index_of(primes[..], 7) {
        _ = fmt.print(out, "7 is at %\n", i)         // i is an int here
    }
    if index_of(primes[..], 4) == none {
        _ = fmt.print(out, "4 is not prime\n")
    }

    third := Node.{ value = 3 }                      // next is none
    second := Node.{ value = 2, next = &third }
    first := Node.{ value = 1, next = &second }
    cur : ?*Node = &first
    while n := cur {
        _ = fmt.print(out, "%\n", n.value)
        cur = n.next
    }
    _ = fmt.print(out, "after 1 comes %\n", unwrap(first.next).value)
    _ = fmt.print(out, "after 3 comes %\n", unwrap(third.next).value)
    return 0
}
