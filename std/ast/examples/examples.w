// The examples of std/ast, shown in its reference (std/STYLE.md §11).
ast :: import "std/ast"

// A macro: it gets the syntax of its argument and returns new code.
square :: fn(e: code) -> code { return #quote($(e) * $(e)) }

test "example: ast" {
    x := 3
    assert(@square(x + 1) == 16)
}

TEXT :: #run ast.format(#quote(f(a,b)  +  -c))

test "example: ast.format" {
    assert(TEXT == "f(a, b) + -c")
}

// The number of arguments of the call c (at compile time).
nargs :: fn(c: code) -> int {
    if call := ast.node(c).call { return ast.count(call.args) }
    return -1
}

test "example: ast.node" {
    assert(#run nargs(#quote(g(1, 2, 3))) == 3)
}

// A statement that declares a name the caller can use (use-site context).
define :: fn(name: string, v: code) -> code { return #quote { $(ast.ident(name)) := $(v) } }

test "example: ast.ident" {
    @define("answer", 42)
    assert(answer == 42)
}
