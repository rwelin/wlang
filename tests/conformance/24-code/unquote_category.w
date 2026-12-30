// rules: code.quote.convert ct.trap.error
// kind: compile-error
// A code value of a category the position does not accept traps
// (requires) when the quote is evaluated: a compile-time trap.
ast :: import "std/ast"
stmt :: fn() -> code { return #quote { x := 1 } }
bad :: fn() -> code { return #quote(1 + $(ast.at(stmt(), 0))) }
S :: #run ast.format(bad())
main :: fn(sys: *System) -> int { return 0 }
