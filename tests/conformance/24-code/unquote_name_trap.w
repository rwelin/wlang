// rules: code.quote.convert
// kind: compile-error
// A string that is not a name, in a name position, traps when the quote is
// evaluated.
ast :: import "std/ast"
bad :: fn(s: string) -> code { return #quote(p.$(s)) }
S :: #run ast.format(bad("not a name"))
main :: fn(sys: *System) -> int { return 0 }
