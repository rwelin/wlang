// rules: type.ptr.autoderef conf.impl.accept
// kind: check
// flags: --lib
S :: struct { x: int; t: T }
T :: struct { y: int }
f :: fn(s: *S) -> int { return s.x + s.t.y + s.*.x }
