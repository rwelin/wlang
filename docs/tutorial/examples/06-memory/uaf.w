fmt :: import "std/fmt"
mem :: import "std/mem"

Node :: struct { value: int; next: ?*Node }

main :: fn(sys: *System) -> int {
    n, err := mem.new(sys.alloc, Node.{ value = 42 })
    if err != ok {
        return 1
    }
    alias := n
    _ = fmt.print(sys.stdout, "value = %\n", alias.value)
    mem.free(sys.alloc, n)
    _ = fmt.print(sys.stdout, "value = %\n", alias.value)    // use after free
    return 0
}
