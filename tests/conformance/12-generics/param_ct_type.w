// rules: generic.param.ct_type ct.materialise.refs
// kind: compile-error
// flags: --lib
f :: fn($xs: []int) -> int { return 0 }
g :: fn() -> int { return f(.{}) }
