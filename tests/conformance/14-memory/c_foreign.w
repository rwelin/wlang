// rules: ctarget.foreign ffi.foreign.decl
// kind: c-run
c :: import "std/c"
fmt :: import "std/fmt"
cabs :: #foreign "abs" unsafe fn(x: c.int) -> c.int
main :: fn(sys: *System) -> int {
    r : i32 = 0
    unsafe { r = cabs(-42) }
    _ = fmt.print(sys.stdout, "%\n", r)
    return 0
}
