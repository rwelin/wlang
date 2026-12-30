// rules: ct.typeinfo.complete
// kind: compile-error
// flags: --lib
S :: struct { a: [unwrap(type_info(S).record)]int }
count :: fn(t: type) -> int { return unwrap(type_info(t).record) }
T :: struct { a: [count(T)]int }
L :: struct { a: u8; b: [field_info(L, 0).offset + 1]int }
