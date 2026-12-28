// rules: type.layout.table type.alias.int mem.ref.layout type.any.repr type.error.repr mem.target.lp64 ct.introspect.v0
// kind: run
fmt :: import "std/fmt"
row :: fn(w: *fmt.Writer, name: string, s: int, a: int) {
    _ = fmt.print(w, "% % %\n", name, s, a)
}
F :: fn(x: int) -> bool
main :: fn(sys: *System) -> int {
    w := sys.stdout
    row(w, "bool", size_of(bool), align_of(bool))
    row(w, "i8", size_of(i8), align_of(i8))
    row(w, "u8", size_of(u8), align_of(u8))
    row(w, "i16", size_of(i16), align_of(i16))
    row(w, "u16", size_of(u16), align_of(u16))
    row(w, "i32", size_of(i32), align_of(i32))
    row(w, "u32", size_of(u32), align_of(u32))
    row(w, "i64", size_of(i64), align_of(i64))
    row(w, "u64", size_of(u64), align_of(u64))
    row(w, "int", size_of(int), align_of(int))
    row(w, "uint", size_of(uint), align_of(uint))
    row(w, "f32", size_of(f32), align_of(f32))
    row(w, "f64", size_of(f64), align_of(f64))
    row(w, "rune", size_of(rune), align_of(rune))
    row(w, "Error", size_of(Error), align_of(Error))
    row(w, "string", size_of(string), align_of(string))
    row(w, "[]u8", size_of([]u8), align_of([]u8))
    row(w, "*u8", size_of(*u8), align_of(*u8))
    row(w, "any", size_of(any), align_of(any))
    row(w, "fn", size_of(F), align_of(F))
    row(w, "rawptr", size_of(rawptr), align_of(rawptr))
    row(w, "[3]u16", size_of([3]u16), align_of([3]u16))
    row(w, "[0]i64", size_of([0]i64), align_of([0]i64))
    _ = fmt.print(w, "% %\n", int == i64, uint == u64)
    return 0
}
