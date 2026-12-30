// rules: macro.hyg.hidden fn.name.display trap.loc.generated
// kind: trap
// The display name of a hidden function is NAME@K, K counting the
// expansions of the module that declare hidden declarations.
gen :: fn(name: code, v: code) -> code {
    return #quote {
        check_ :: fn(x: int) { assert(x > 0) }
        $(name) :: fn() { check_($(v)) }
    }
}
@gen(fine, 1)
@gen(broken, 0)
main :: fn(sys: *System) -> int {
    fine()
    broken()
    return 0
}
