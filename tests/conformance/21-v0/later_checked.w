// rules: conf.impl.later v0.parse.full v0.later.checked
// kind: compile-error
// flags: --lib
// [later] constructs found by the checker: each is an ordinary error of its
// unit (here one per function).
h :: fn() -> int { return offset_of(int, "x") }
k :: fn() -> int { return type_info(int) }
n :: fn(s: string) {
    switch s {
    case "a":
    }
}
