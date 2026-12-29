// Interpreter benchmark: a loop over a boxed array (300 M IR instructions).
main :: fn(sys: *System) -> int {
    xs: [1000]int
    s := 0
    for k in 0..20000 {
        for i in 0..1000 {
            xs[i] = xs[i] + i
            s +%= xs[i]
        }
    }
    return s & 255
}
