// rules: macro.call.block macro.splice.check
// kind: run
// A trailing block is the last argument; break, continue and return in it
// refer to the invocation's enclosing loop and function.
ast :: import "std/ast"
fmt :: import "std/fmt"

twice :: fn(body: code) -> code { return #quote { $(body); $(body) } }
logged :: fn(w: code, name: string, body: code) -> code {
    return #quote {
        _ = fmt.print($(w), "enter %\n", $(name))
        $(body)
        _ = fmt.print($(w), "leave %\n", $(name))
    }
}

find :: fn(xs: []int, x: int) -> int {
    for v, i in xs {
        @twice() {
            if v == x { return i }
        }
    }
    return -1
}

main :: fn(sys: *System) -> int {
    w := sys.stdout
    n := 0
    @twice() { n += 1 }
    for i in 0..10 {
        @logged(w, "body") {
            if i == 1 { break }
            n += 10
        }
    }
    xs := [3]int.{ 5, 6, 7 }
    _ = fmt.print(w, "% %\n", n, find(xs[..], 7))
    return 0
}
