// rules: ct.must.exec fn.ensures.eval ct.trap.fail
// kind: compile-error
// cmd: run
// An ensures clause that does not must execute, whose compile-time
// evaluation checks another instantiation's body: that body's must-execute
// trap still dooms it, reported at main's boundary call.
helper2 :: fn($T: type) -> int { return field_info(T, 0).offset }
f :: fn($T: type, d: bool) -> (r: int)
    ensures r >= #run helper2(T)
{
    if d { return 1 }
    panic("no")
}
main :: fn(sys: *System) -> int { k := 1; x := f(int, k > 0); return helper2(int) + x }
