// rules: ct.build.option
// kind: compile-error
// The name must be a comptime-known string naming a build option (E0913
// at the argument; E0486 when it is not comptime-known, E0450 when it is
// not a string).
f :: fn(s: string) -> string {
    return build_option(s)
}
g :: fn() -> string {
    return build_option(1)
}
h :: fn() -> string {
    return build_option("")
}
main :: fn(sys: *System) -> int {
    return 0
}
