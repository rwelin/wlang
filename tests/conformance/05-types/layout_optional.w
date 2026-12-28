// rules: type.opt.niche type.opt.flag type.layout.multiple
// kind: run
fmt :: import "std/fmt"
F :: fn() -> int
P :: *int
D :: distinct []u8
row :: fn(w: *fmt.Writer, name: string, s: int, a: int) {
    _ = fmt.print(w, "% % %\n", name, s, a)
}
main :: fn(sys: *System) -> int {
    w := sys.stdout
    row(w, "?*int", size_of(?P), align_of(?P))
    row(w, "?any", size_of(?any), align_of(?any))
    row(w, "?fn", size_of(?F), align_of(?F))
    row(w, "?[]int", size_of(?[]int), align_of(?[]int))
    row(w, "?string", size_of(?string), align_of(?string))
    row(w, "?distinct", size_of(?D), align_of(?D))
    row(w, "?int", size_of(?int), align_of(?int))
    row(w, "?u8", size_of(?u8), align_of(?u8))
    row(w, "?i32", size_of(?i32), align_of(?i32))
    row(w, "?bool", size_of(?bool), align_of(?bool))
    row(w, "?[3]u16", size_of(?[3]u16), align_of(?[3]u16))
    row(w, "??", size_of(?struct { a: u8; b: u16; c: u8 }), align_of(?struct { a: u8; b: u16; c: u8 }))
    row(w, "?rawptr", size_of(?rawptr), align_of(?rawptr))
    return 0
}
