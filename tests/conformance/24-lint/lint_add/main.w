// --lint-add enables a lint for every module of the project, the root
// module included, and for no module of std. The root does not import
// std/lint: `lint` names it (lint.add.scope).
fmt    :: import "std/fmt"
shapes :: import "shapes"

Color :: enum { red; green; blue }

name :: fn(c: Color) -> string {
    switch c {
    case .red: return "red"
    else: return "other"
    }
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% %\n", name(.blue), shapes.sides(.dot))
    return 0
}
