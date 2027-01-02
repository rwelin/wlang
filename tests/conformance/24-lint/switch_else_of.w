// rules: std.lint.switch_else lint.enable
// kind: compile-error
// flags: --lib
// lint.switch_else_of(T) reports the else of the switches on T, or on a
// pointer to T for a union, only; another type's switch is not reported.
lint :: import "std/lint"

#lint lint.switch_else_of(Shape)

Color :: enum { red; green }
Shape :: union { circle: f64; square: f64; dot }

a :: fn(c: Color) -> int {
    switch c {
    case .red: return 1
    else: return 0
    }
}
b :: fn(s: *Shape) -> int {
    switch s {
    case .dot: return 1
    else: return 0
    }
}
c :: fn(s: Shape) -> int {
    switch s {
    case .circle, Shape.square: return 1
    else: return 0
    }
}
