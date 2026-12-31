// A trap while a macro runs: the last frame is the invocation.
boom :: fn(v: code) -> code {
    assert(false)
    return v
}

main :: fn(sys: *System) -> int { return @boom(0) }
