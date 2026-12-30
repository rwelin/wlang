// rules: macro.call.callee
// kind: compile-error
// The callee must be a module-scope function returning code.
f :: fn(x: int) -> int { return x }
main :: fn(sys: *System) -> int {
    return @f(1)
}
