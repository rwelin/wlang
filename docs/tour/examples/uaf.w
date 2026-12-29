mem :: import "std/mem"
fmt :: import "std/fmt"

Node :: struct { value: int; next: ?*Node }

main :: fn(sys: *System) -> int {
    n, err := mem.new(sys.alloc, Node.{ value = 42 })
    if err != ok { return 1 }
    _ = fmt.print(sys.stdout, "value = %\n", n.value)
    mem.free(sys.alloc, n)
    _ = fmt.print(sys.stdout, "value = %\n", n.value)   // use after free
    return 0
}
