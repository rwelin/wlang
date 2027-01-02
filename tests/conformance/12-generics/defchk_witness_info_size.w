// rules: generic.body.per_inst expr.select.kinds
// kind: compile-error
// flags: --lib
// A witness of the definition check of 24-macro/cascade_bad_type_arg.w (M2a,
// TD-C40): TypeInfo has no variant `size`; instantiated with int, both bodies
// report it (the erroneous declarations of the original stay).
ast :: import "std/ast"
enums :: import "std/enums"
derive :: import "std/derive"
Empty :: enum {}
Q :: struct { o: ??int }
@enums.to_string(Empty, empty_name)
@derive.eq(Q, q_eq)
bytes_of :: fn($T: type) -> code { return #quote($(type_info(T).size)) }
N :: @bytes_of(Empty)
g :: fn($T: type) -> int { return type_info(T).size }
M :: #run g(Empty)
O :: @bytes_of(int)
P :: #run g(int)
