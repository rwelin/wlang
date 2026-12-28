// rules: lex.int.max limit.lit.int
// kind: compile-error
// flags: --lib
A : u64 : 18446744073709551615
B : u64 : 18446744073709551616
