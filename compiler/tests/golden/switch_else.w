// The reports of lint.switch_else and lint.switch_else_of, enabled from
// the command line (--lint-add), name the members an else covers.
Color :: enum { red; green; blue }
Shape :: union { circle: f64; square: f64; dot }

name :: fn(c: Color) -> string {
    switch c {
    case .red: return "red"
    else: return "another colour"
    }
}

all :: fn(c: Color) -> int {
    switch c {
    case .red, .green, .blue: return 1
    else: return 0
    }
}

area :: fn(s: *Shape) -> f64 {
    switch s {
    case .circle(r): return 3.0 * r * r
    else: return 0.0
    }
}

dots :: fn(s: Shape) -> bool {
    switch s {
    case .dot: return true
    #tag lint.intended_else
    else: return false
    }
}

lint :: import "std/lint"

main :: fn(sys: *System) -> int {
    s := Shape.dot
    if name(.red) == "" || all(.red) == 0 || area(&s) > 0.0 || !dots(s) { return 1 }
    return 0
}
