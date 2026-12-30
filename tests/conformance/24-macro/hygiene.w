// rules: macro.hyg.context macro.hyg.mark macro.hyg.resolve macro.hyg.unique
// kind: run
// Names a macro's quote declares do not capture or conflict with names
// of the invocation's scope, nor with those of another expansion;
// use-site names (arguments, ast.ident) resolve at the invocation; fresh
// names only to their own binding.
ast :: import "std/ast"
fmt :: import "std/fmt"

limit :: 100

// declares tmp (quote context): invisible to the user's code
swap :: fn(a: code, b: code) -> code {
    return #quote {
        tmp := $(a)
        $(a) = $(b)
        $(b) = tmp
    }
}

// refers to `limit` of this module, whatever the invocation's scope has
capped :: fn(e: code) -> code { return #quote(min($(e), limit)) }

// declares a use-site name: the user's code can refer to it
define :: fn(name: string, v: code) -> code { return #quote { $(ast.ident(name)) := $(v) } }

// a fresh name per call
counter :: fn(steps: code) -> code {
    i := ast.fresh("i")
    return #quote {
        $(i) := 0
        while $(i) < 3 { $(i) += 1 }
        $(steps) += $(i)
    }
}

main :: fn(sys: *System) -> int {
    tmp := 7
    x := 1
    y := 2
    @swap(x, y)
    @swap(x, tmp)
    limit := 5
    c := @capped(1000)
    @define("made", tmp * 2)
    steps := 0
    @counter(steps)
    @counter(steps)
    _ = fmt.print(sys.stdout, "% % % % % % %\n", tmp, x, y, limit, c, made, steps)
    return 0
}
