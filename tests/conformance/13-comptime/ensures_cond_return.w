// rules: ct.must.exec fn.ensures.eval ct.trap.dep
// kind: trap
// The same when the only return is conditional: the ensures clause does
// not must execute, and the program panics.
f :: fn($T: type, d: bool) -> (r: int)
    ensures r == field_info(T, 0).offset
{
    if d { return 1 }
    panic("no")
}
main :: fn(sys: *System) -> int { k := 1; return f(int, k > 5) }
