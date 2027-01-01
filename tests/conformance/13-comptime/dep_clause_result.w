// rules: generic.req.inst
// kind: compile-error
// cmd: run
// The compile-time clauses are checked before the result types: the
// violated clause is reported (E0607), not the trap of the result type.
meta :: import "std/meta"
names :: fn($t: type) -> [meta.field_count(t)]string
    requires type_info(t).record != none
{
    r: [meta.field_count(t)]string
    return r
}
main :: fn(sys: *System) -> int {
    n := names(int)
    return len(n)
}
