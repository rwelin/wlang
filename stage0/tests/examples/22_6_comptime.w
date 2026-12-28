// spec 22.6 Compile-time execution and generic types [v0] (extracted verbatim)
fib :: fn(n: int) -> int
    requires n >= 0
{
    if n < 2 { return n }
    return fib(n - 1) + fib(n - 2)
}

FIB_20 :: fib(20)                  // constant initialisers run at compile time

answer :: fn() -> int {
    return #run fib(25)            // evaluated once by the compiler
}

pub Matrix :: fn($R: int, $C: int) -> type
    requires R > 0 && C > 0        // a compile error at the use site if violated
{
    return struct { pub cells: [R * C]f64 }
}

pub identity3 :: fn() -> Matrix(3, 3) {
    m : Matrix(3, 3)
    for i in 0..3 {
        m.cells[i * 3 + i] = 1.0
    }
    return m
}

KEYWORDS :: [_]string.{ "fn", "struct", "enum", "union" }

pub is_keyword :: fn(s: string) -> bool {
    for k in KEYWORDS {
        if k == s { return true }
    }
    return false
}
