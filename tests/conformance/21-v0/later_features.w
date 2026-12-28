// rules: conf.impl.later v0.parse.full
// kind: compile-error
// flags: --lib
f :: fn(xs: []int, p: int) {
    parallel(p) for x in xs {}
}
g :: fn() {
    #unchecked { }
}
h :: fn() -> int { return offset_of(int, "x") }
k :: fn() -> int { return type_info(int) }
m :: #export "m" fn() {}
n :: fn(s: string) {
    switch s {
    case "a":
    }
}
q :: fn() {
    #insert "x := 1"
}
r :: fn() -> int { return #run g2(#system) }
g2 :: fn(s: *System) -> int { return 1 }
