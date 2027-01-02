// rules: ct.must.exec fn.ensures.eval ct.trap.dep
// kind: trap
// An ensures clause with a dependent trap, in a function whose body
// always panics: no return executes, so neither does the clause.
f :: fn($T: type) -> (r: int)
    ensures r == field_info(T, 0).offset
{
    panic("no")
}
main :: fn(sys: *System) -> int { return f(int) }
