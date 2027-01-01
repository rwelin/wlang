// rules: ct.trap.fail fn.requires.const_args
// kind: compile-error
// cmd: run
// A violated constant-argument clause that must execute in an
// instantiation is its own witness: E0608 at that call. (get_x(i64) is
// also compile-time-only, as std/meta's functions are: E0485 at main's call.)
meta :: import "std/meta"
get_x :: fn($t: type) -> int { return meta.offset_of(t, "x") }
main :: fn(sys: *System) -> int { return get_x(int) }
