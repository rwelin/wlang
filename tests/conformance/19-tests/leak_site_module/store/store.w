mem :: import "std/mem"

pub keep :: fn(a: *Allocator, v: int) -> int {
    p, err := mem.new(a, v)
    if err != ok { return 0 }
    return p.*
}
