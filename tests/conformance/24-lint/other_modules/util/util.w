// Pure helpers.
pub twice :: fn(x: int) -> int { return 2 * x }

// Not pure: it calls through a function value.
pub count :: fn(xs: []int) -> int {
    f := pick()
    return f(len(xs))
}

pick :: fn() -> fn(n: int) -> int { return twice }
