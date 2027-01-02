// rules: ct.dep.param ct.trap.dep
// kind: run
// A long chain of locals, each computed from the one before, passed to a
// generic: finding whether the argument depends on the type parameters
// takes time linear in the chain (it was exponential).
g :: fn($T: type, x: T) -> T { return x }
h :: fn($T: type) -> int {
    a0: int = 1
    a1: int = a0 + a0
    a2: int = a1 + a1
    a3: int = a2 + a2
    a4: int = a3 + a3
    a5: int = a4 + a4
    a6: int = a5 + a5
    a7: int = a6 + a6
    a8: int = a7 + a7
    a9: int = a8 + a8
    a10: int = a9 + a9
    a11: int = a10 + a10
    a12: int = a11 + a11
    a13: int = a12 + a12
    a14: int = a13 + a13
    a15: int = a14 + a14
    a16: int = a15 + a15
    a17: int = a16 + a16
    a18: int = a17 + a17
    a19: int = a18 + a18
    a20: int = a19 + a19
    a21: int = a20 + a20
    a22: int = a21 + a21
    a23: int = a22 + a22
    a24: int = a23 + a23
    a25: int = a24 + a24
    a26: int = a25 + a25
    return g(int, a26)
}
main :: fn(sys: *System) -> int { return h(bool) - 67108864 }
