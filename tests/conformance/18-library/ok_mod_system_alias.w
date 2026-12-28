// rules: core.system.def decl.unique.universe conf.impl.accept
// kind: check
// flags: --lib
core :: import "std/core"
f :: fn(a: *System, b: *core.System, c: *Allocator) -> bool { return a == b && c == a.alloc }
