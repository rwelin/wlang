// rules: generic.infer.mismatch
// kind: compile-error
// flags: --lib
elems :: fn(xs: []$T) -> int { return len(xs) }
f :: fn() -> int { return elems(5) }
