// --def-check=report leaves a program's diagnostics and exit status as
// they are: only its report lines are added.
twice :: fn(x: $T) -> T {
    y: bool = 1
    return x
}
main :: fn(sys: *System) -> int {
    n: int = "two"
    return twice(n)
}
