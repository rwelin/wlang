// rules: std.core.api mem.alloc.arena
// kind: run
fmt :: import "std/fmt"
str :: import "std/str"
mem :: import "std/mem"
main :: fn(sys: *System) -> int {
    w := sys.stdout
    ar := mem.arena(sys.alloc, 64)
    defer mem.arena_release(&ar)
    al := mem.arena_allocator(&ar)
    b := str.builder(&al)
    for i in 0..20 { _ = fmt.append(&b, "%,", i) }
    s := str.finish(&b)
    _ = fmt.print(w, "% %\n", len(s), s[..10])
    mem.arena_reset(&ar)
    b2 := str.builder(&al)
    _ = str.append(&b2, "after reset")
    _ = fmt.print(w, "%\n", str.finish(&b2))
    return 0
}
