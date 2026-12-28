// rules: mem.header.max std.core.api
// kind: run
// a request larger than 2^32 - 17 bytes fails with OutOfMemory
fmt :: import "std/fmt"
mem :: import "std/mem"
main :: fn(sys: *System) -> int {
    xs, err := mem.make(u8, sys.alloc, 4294967280)
    _ = fmt.print(sys.stdout, "% %\n", len(xs), err)
    return 0
}
