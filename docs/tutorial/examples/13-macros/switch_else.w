fmt  :: import "std/fmt"
lint :: import "std/lint"

Shape :: union { circle: f64; square: f64; triangle: f64 }

corners :: fn(s: Shape) -> int {
    switch s {
    case .square: return 4
    else: return 0
    }
}

round :: fn(s: Shape) -> bool {
    switch s {
    case .circle: return true
    #tag lint.intended_else
    else: return false
    }
}

main :: fn(sys: *System) -> int {
    t := Shape.triangle(2.0)
    _ = fmt.print(sys.stdout, "% %\n", corners(t), round(t))
    return 0
}
