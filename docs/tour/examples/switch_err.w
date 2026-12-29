Color :: enum { red; green; blue }

describe :: fn(c: Color) -> string {
    switch c {
    case .red:   return "warm"
    case .green: return "cool"
    }
}

main :: fn(sys: *System) -> int { return 0 }
