// rules: conf.impl.accept
// kind: run
// example: 22_5.w
// spec 22.5 Tagged unions and exhaustive switch, with a main
mem :: import "std/mem"

pub Pair :: struct { pub left: *Expr; pub right: *Expr }

pub Expr :: union {
    num: i64
    neg: *Expr
    add: Pair
}

pub eval :: fn(e: *Expr) -> i64 {
    switch e {
    case .num(v):
        return v
    case .neg(inner):
        return -eval(inner)                  // traps on overflow
    case .add(p):
        return eval(p.left) + eval(p.right)
    }
}

pub is_zero_literal :: fn(e: *Expr) -> bool {
    if v := e.num {
        return v == 0
    }
    return false
}

pub sum :: fn(a: *Allocator, x: i64, y: i64) -> (*Expr, Error) {
    left, err := mem.new(a, Expr.num(x))
    if err != ok { return _, err }
    right, err := mem.new(a, Expr.num(y))    // err is reused, right is new
    if err != ok {
        mem.free(a, left)
        return _, err                        // _ is a poison *Expr
    }
    return mem.new(a, Expr.add(Pair.{ left = left, right = right }))
}

fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    e, err := sum(sys.alloc, 40, 2)
    if err != ok { return 1 }
    n, e2 := mem.new(sys.alloc, Expr.neg(e))
    if e2 != ok { return 1 }
    z := Expr.num(0)
    _ = fmt.print(sys.stdout, "% % % %\n", eval(e), eval(n), is_zero_literal(&z), is_zero_literal(e))
    if p := e.add {
        mem.free(sys.alloc, p.left)
        mem.free(sys.alloc, p.right)
    }
    mem.free(sys.alloc, e)
    mem.free(sys.alloc, n)
    return 0
}
