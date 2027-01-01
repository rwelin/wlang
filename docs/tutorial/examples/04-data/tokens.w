fmt :: import "std/fmt"

Op :: enum { add; sub; mul }

// A tagged union: a Token is exactly one of these variants.
Token :: union {
    number: int
    op:     Op
    lparen
    rparen
}

symbol :: fn(op: Op) -> string {
    switch op {
    case .add: return "+"
    case .sub: return "-"
    case .mul: return "*"
    }
}

describe :: fn(w: *fmt.Writer, t: Token) {
    switch t {
    case .number(n): _ = fmt.print(w, "number %\n", n)
    case .op(o):     _ = fmt.print(w, "operator %\n", symbol(o))
    case .lparen, .rparen: _ = fmt.print(w, "parenthesis\n")
    }
}

main :: fn(sys: *System) -> int {
    // ( 2 + 3 ) * 4
    tokens := [_]Token.{ .lparen, .number(2), .op(.add), .number(3), .rparen, .op(.mul), .number(4) }
    sum := 0
    for t in tokens {
        describe(sys.stdout, t)
        if n := t.number {           // a ?int: none unless t is a number
            sum += n
        }
    }
    _ = fmt.print(sys.stdout, "the numbers add up to %\n", sum)
    return 0
}
