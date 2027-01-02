// rules: generic.def.rtdep generic.def.pending
// kind: run
// len(a) and type_of(x) read run-time locals, but are comptime-known from
// types for every binding: no run-time dependence, and the definition
// check accepts them (they are pending on T).
half :: fn(a: [4]$T) -> int {
    K :: len(a)                 // constant initialiser, refers to parameter a
    b: [len(a)]u8               // array length, refers to parameter a
    x := a[0]
    y: type_of(x) = x           // type position, refers to variable x
    _ = y
    return K / 2 + len(b) - 6
}
main :: fn(sys: *System) -> int { x: [4]int; return half(x) }
