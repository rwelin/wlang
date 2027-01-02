// rules: ct.typeinfo.known ct.typeinfo.complete
// kind: compile-error
// An instantiation with an error of its own, needed by an evaluation
// while a type is incomplete: both are reported.
count :: fn($t: type) -> int {
    x: int = 1
    y := x + true
    return unwrap(type_info(t).record)
}
S :: struct { a: int; b: [count(S)]int }
main :: fn(sys: *System) -> int { return 0 }
