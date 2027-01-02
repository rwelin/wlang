// rules: std.lint.switch_else lint.enable decl.tag.form
// kind: compile-error
// flags: --lib
// lint.switch_else reports the else of each switch on an enum or union, a
// pointer to a union or a distinct enum, in bodies, function literals,
// tests and spliced code, but not an else tagged intended_else, nor one on
// other types, nor in a generic body.
lint :: import "std/lint"

#lint lint.switch_else

Color :: enum { red; green; blue }
Hue :: distinct Color
Shape :: union { circle: f64; dot }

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
c :: fn(h: Hue) -> int {
    switch h {
    case cast(Hue, Color.red), cast(Hue, Color.blue): return 1
    else: return 0
    }
}
d :: fn(c: Color) -> int {
    switch c {
    case .red: return 1
    #tag lint.intended_else
    else: return 0
    }
}
e :: fn(n: int, s: Shape) -> int {
    switch n {
    case 1: return 1
    else:
    }
    switch s {
    case .circle, .dot: return 2
    }
}
f :: fn($T: type, c: Color) -> int {
    switch c {
    case .red: return 1
    else: return 0
    }
}
g :: fn(c: Color) -> int {
    h := fn(s: Shape) -> int {
        switch s {
        case .circle(r): return 1
        else: return 0
        }
    }
    return f(int, c) + h(.dot) + @twice(c)
}
twice :: fn(x: code) -> code {
    return #quote(fn(c: Color) -> int { switch c { case .green: return 2; else: return 0 } }($(x)))
}
test "t" {
    x := Color.red
    switch x {
    case .blue:
    else:
    }
}
