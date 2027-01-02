// rules: std.core.api std.diag.writer_sink mem.alloc.arena
// kind: run
fmt :: import "std/fmt"
str :: import "std/str"
mem :: import "std/mem"
diag :: import "std/diag"
Parse :: error "parse error"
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
    sink := diag.writer_sink(w)
    diag.report(&sink, Parse, diag.Loc.{ file = "in.txt", line = 3, col = 7 }, "unexpected token")
    return 0
}
