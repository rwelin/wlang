Op :: enum { add; sub; mul }

symbol :: fn(op: Op) -> string {
    switch op {
    case .add: return "+"
    case .sub: return "-"
    }
}

main :: fn(sys: *System) -> int { return 0 }
