// rules: ct.typeinfo.known ct.typeinfo.complete diag.report.per_unit
// kind: compile-error
// An instantiation with an error of its own, needed by an evaluation
// while a type is incomplete: its body's first error is reported
// (diag.report.per_unit), and the evaluation reports nothing more.
count :: fn($t: type) -> int {
    x: int = 1
    y := x + true
    return unwrap(type_info(t).record)
}
S :: struct { a: int; b: [count(S)]int }
main :: fn(sys: *System) -> int { return 0 }
