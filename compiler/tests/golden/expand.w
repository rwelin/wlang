// w1 expand: each expansion in canonical text, nested ones under their
// parent, hidden names as NAME@K.
gen :: fn(name: code) -> code {
    return #quote {
        helper :: fn(x: int) -> int { return x * 2 }
        $(name) :: fn() -> int { return helper(@twice(21)) }
    }
}
twice :: fn(v: code) -> code { return #quote($(v) + $(v)) }
none_ :: fn() -> code { return #quote {} }

@gen(f)
@gen(g)
@none_()

main :: fn(sys: *System) -> int {
    @none_()
    return f() - g()
}
