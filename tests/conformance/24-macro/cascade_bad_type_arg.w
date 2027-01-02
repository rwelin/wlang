// rules: diag.report.cascade macro.call.meaning ct.typeinfo.def generic.def.check
// kind: compile-error
// flags: --lib
// A macro whose $ type argument is an erroneous declaration is not
// expanded: only the declaration's error is reported (std macros, a user
// macro and #run alike); and the definition checks' (E0453: no `size`).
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
