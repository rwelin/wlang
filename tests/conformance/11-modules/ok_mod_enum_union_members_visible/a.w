u :: import "util"
f :: fn(c: u.Color, s: u.Shape) -> int {
    if c == .red { return 1 }
    if c == u.Color.blue { return 2 }
    switch s {
    case .dot: return 3
    case .circle(r): return r
    }
}
