// Run-time and compile-time traps in spliced code.
div :: fn(a: code, b: code) -> code { return #quote($(a) / $(b)) }
mid :: fn(a: code) -> code { return #quote(1 + @div($(a), 0)) }

main :: fn(sys: *System) -> int {
    x := 7
    return @mid(x)
}
