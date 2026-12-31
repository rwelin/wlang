// rules: stmt.term.def
// kind: check
// flags: --lib
prof :: import "std/prof"
E :: enum { a; b }
f1 :: fn() -> int { while true {} }
f2 :: fn(x: bool) -> int { if x { return 1 } else { return 2 } }
f3 :: fn(e: E) -> int {
    switch e {
    case .a: return 1
    case .b: panic("b")
    }
}
f4 :: fn() -> int { { return 1 } }
f5 :: fn() -> int { unsafe { return 1 } }
f6 :: fn() -> int { @prof.zone("z") { return 1 } }
f7 :: fn() -> int {
    while true {
        while true { break }    // targets the inner loop only
    }
}
f8 :: fn(x: int) -> int {
    switch x {
    case 1: return 1
    else: return 0
    }
}
