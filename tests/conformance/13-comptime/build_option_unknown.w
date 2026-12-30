// rules: ct.build.option
// kind: compile-error
// a name that is not a build option is E0913 at the argument
main :: fn(sys: *System) -> int {
    x := build_option("release")
    return len(x)
}
