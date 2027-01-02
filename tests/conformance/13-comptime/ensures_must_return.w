// rules: ct.must.exec fn.ensures.eval ct.trap.fail
// kind: compile-error
// cmd: run
// A return that must execute makes the ensures clause must execute too:
// its dependent trap is an error.
f :: fn($T: type, d: bool) -> (r: int)
    ensures r == field_info(T, 0).offset
{
    if d { panic("no") }
    return 1
}
main :: fn(sys: *System) -> int { k := 1; return f(int, k > 5) }
