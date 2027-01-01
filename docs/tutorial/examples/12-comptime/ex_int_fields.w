fmt  :: import "std/fmt"
meta :: import "std/meta"

Order :: struct {
    id:       int
    customer: string
    count:    int
    paid:     bool
}

// The number of t's fields whose type is int. Runs only at compile
// time: t is a type parameter without $.
int_fields :: fn(t: type) -> int {
    n := 0
    for i in 0..meta.field_count(t) {
        if field_info(t, i).type == int { n += 1 }
    }
    return n
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "Order has % int fields\n", #run int_fields(Order))
    return 0
}
