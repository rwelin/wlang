// rules: code.type.ct_only macro.insert.operand
// kind: run
// Constants of type code are permitted; #insert splices them.
ast :: import "std/ast"
fmt :: import "std/fmt"

A :: 2
B :: 3
SUM :: #quote(A + B)
STEP :: #quote { assert(A + B == 5, "sum") }
TEXT :: #run ast.format(SUM)

main :: fn(sys: *System) -> int {
    total := #insert SUM + 2
    #insert STEP
    _ = fmt.print(sys.stdout, "% %\n", total, TEXT)
    return 0
}
