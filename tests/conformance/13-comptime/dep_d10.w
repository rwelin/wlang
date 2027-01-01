// rules: generic.arg.eval ct.trap.dep ct.trap.fail trap.report.eval
// kind: compile-error
// cmd: run
// A type argument that is evaluated at compile time (it refers to no
// run-time local) and traps, depending on the instantiation's parameter:
// the witness of wrap(u8), E0901 with the chain.
pick :: fn(wide: bool) -> type {
    if wide { return i64 }
    panic("no narrow type")
}
size :: fn($t: type) -> int { return size_of(t) }
wrap :: fn($T: type) -> int { return size(pick(size_of(T) > 4)) }
main :: fn(sys: *System) -> int { return wrap(u8) }
