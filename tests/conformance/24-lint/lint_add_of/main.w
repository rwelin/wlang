// --lint-add=EXPR is evaluated in the root module: a name it declares
// (shapes) and a std module it does not import (lint) can both be used.
shapes :: import "shapes"

Color :: enum { red; green; blue }

kind :: fn(c: Color, s: shapes.Shape) -> int {
    switch c {
    case .red: return 1
    else:
    }
    switch s {
    case .circle: return 2
    else: return 3
    }
}
