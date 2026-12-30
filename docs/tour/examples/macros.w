ast :: import "std/ast"
fmt :: import "std/fmt"

// A macro is an ordinary function from code to code.
square :: fn(e: code) -> code {
    return #quote($(e) * $(e))
}

// The trailing block is the last code argument.
repeat :: fn(n: int, body: code) -> code {
    l := ast.list()
    for i in 0..n { l = ast.concat(l, body) }
    return l
}

// Names a quote declares are hygienic: this `tmp` is not the caller's.
swap :: fn(a: code, b: code) -> code {
    return #quote {
        tmp := $(a)
        $(a) = $(b)
        $(b) = tmp
    }
}

SHOWN :: #run ast.format(square(#quote(x + 1)))

main :: fn(sys: *System) -> int {
    w := sys.stdout
    x := 3
    _ = fmt.print(w, "% expands to %, = %\n", "@square(x + 1)", SHOWN, @square(x + 1))
    @repeat(2) {
        _ = fmt.print(w, "hello\n")
    }
    tmp, y := 1, 2
    @swap(tmp, y)
    _ = fmt.print(w, "tmp = %, y = %\n", tmp, y)
    return 0
}
