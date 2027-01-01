ast :: import "std/ast"
fmt :: import "std/fmt"

// A macro is an ordinary function from code to code.
// @show(w, e) prints the source text of e and its value.
show :: fn(w: code, e: code) -> code {
    return #quote {
        _ = fmt.print($(w), "% = %\n", $(ast.format(e)), $(e))
    }
}

// The block after an invocation is its last code argument.
twice :: fn(body: code) -> code {
    return ast.concat(body, body)
}

// Names a quote declares are hygienic: this tmp is not the caller's.
swap :: fn(a: code, b: code) -> code {
    return #quote {
        tmp := $(a)
        $(a) = $(b)
        $(b) = tmp
    }
}

main :: fn(sys: *System) -> int {
    out := sys.stdout
    x := 6
    @show(out, x * 7)
    @show(out, x > 5 && x % 2 == 0)
    @twice() {
        x += 1
    }
    @show(out, x)
    tmp, y := 1, 2
    @swap(tmp, y)
    @show(out, tmp)
    @show(out, y)
    return 0
}
