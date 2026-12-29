// rules: err.detail.forward stmt.return.call_types
// kind: compile-error
// flags: --lib
D1 :: struct { pub at: int }
D2 :: struct { pub at: int }
f :: fn() -> (int, Error(D1)) { return 1, ok }
g :: fn() -> (int, Error(D2)) { return f() }
c :: fn() -> Error(D1) { return ok }
h :: fn() -> Error(D2) { return c() }
