// rules: err.detail.type
// kind: compile-error
// flags: --lib
D :: struct { pub p: *int }
f :: fn() -> Error(D) { return ok }
