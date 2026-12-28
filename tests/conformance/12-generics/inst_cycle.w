// rules: generic.inst.cycle
// kind: compile-error
// flags: --lib
// the result type of g(n) needs the instantiation g(n) itself
g :: fn($n: int) -> [len(g(n))]u8 { return .{} }
h :: fn() -> int { return len(g(1)) }
