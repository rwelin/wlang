// names that the C target's prelude also uses after a "w_check_" prefix
pub block :: fn(x: int) -> int { return x - 1 }
pub ref :: fn(x: int) -> int { return x + 1 }
pub slice :: fn(x: int) -> int { return x * 2 }
pub t1_size :: fn(x: int) -> int { return x * 3 }
