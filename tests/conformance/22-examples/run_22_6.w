// rules: conf.impl.accept
// kind: run
// example: 22_6.w
// spec 22.6 Compile-time execution and generic types, with a main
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

fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    m := identity3()
    _ = fmt.print(sys.stdout, "FIB_20 = %, answer = %\n", FIB_20, answer())
    _ = fmt.print(sys.stdout, "diag = % % %, off = %\n", m.cells[0], m.cells[4], m.cells[8], m.cells[1])
    _ = fmt.print(sys.stdout, "size = %, % %\n", size_of(Matrix(3, 3)), is_keyword("enum"), is_keyword("let"))
    _ = fmt.print(sys.stdout, "%\n", type_name(Matrix(2, 3)))
    return 0
}
