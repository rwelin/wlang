// rules: ct.typeinfo.def
// kind: compile-error
// flags: --lib
S :: struct { a: int }
A :: field_info(S, 0).offset
B :: field_info(S, 1).offset
C :: field_info(S, -1).offset
