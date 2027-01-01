// rules: ct.trap.dep ct.must.exec
// kind: run
// A failing query under a run-time condition, in an instantiation
// evaluated at compile time with the condition false: no error.
name0 :: fn($t: type, want: bool) -> string {
    if want { return field_info(t, 0).name }
    return "?"
}
N :: #run len(name0(int, false))
main :: fn(sys: *System) -> int { return N - 1 }
