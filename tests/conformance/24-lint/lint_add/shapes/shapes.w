// A module of the project: linted too.
pub Shape :: union { circle: f64; square: f64; dot }

pub sides :: fn(s: Shape) -> int {
    switch s {
    case .square: return 4
    else: return 0
    }
}
