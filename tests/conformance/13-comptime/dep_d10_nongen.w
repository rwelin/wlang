// rules: generic.arg.eval
// kind: compile-error
// cmd: run
// A type argument evaluated at compile time that traps, outside an
// instantiation: E0486 at the argument, with the trap.
pick :: fn(wide: bool) -> type {
    if wide { return i64 }
    panic("no narrow type")
}
size :: fn($t: type) -> int { return size_of(t) }
main :: fn(sys: *System) -> int { return size(pick(false)) }
