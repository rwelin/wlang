// spec 22.5 Tagged unions and exhaustive switch [v0] (extracted verbatim)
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
