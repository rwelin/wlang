// The native target rejects #foreign functions (mem.target.native_foreign):
// a clear message, exit status 1 and no output file.
c :: import "std/c"
puts :: #foreign "puts" unsafe fn(s: rawptr) -> c.int
main :: fn(sys: *System) -> int {
    unsafe { _ = puts(cast(rawptr, cast(uint, 0))) }
    return 0
}
