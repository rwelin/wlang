// rules: syn.foreign.type_ctx ffi.foreign.decl
// kind: run
// the operand of #foreign is parsed in type context: the function type is
// not a literal even though a block statement follows on the next line
c :: import "std/c"
fmt :: import "std/fmt"
cabs :: #foreign "abs" unsafe fn(x: c.int) -> c.int
main :: fn(sys: *System) -> int {
    r : i32 = 0
    unsafe {
        r = cabs(-42)
    }
    _ = fmt.print(sys.stdout, "%\n", r)
    return 0
}
