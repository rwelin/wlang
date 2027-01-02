// rules: generic.def.select
// kind: run
// A trapping #run in a local function under a pending switch clause.
div :: fn(a: int, b: int) -> int { return a / b }
E :: enum { a; b }
g :: fn($e: E) -> int {
    switch e {
    case .a:
        inner :: fn() -> int { X :: #run div(1, 0); return X }
        return inner()
    case .b: return 0
    }
}
main :: fn(sys: *System) -> int { return g(.b) }
