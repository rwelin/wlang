fmt :: import "std/fmt"

fib :: fn(n: int) -> int {
    if n < 2 { return n }
    return fib(n - 1) + fib(n - 2)
}

// Any function can run at compile time; this table is built by the compiler.
squares_table :: fn() -> [8]int {
    t : [8]int
    for i in 0..8 { t[i] = i * i }
    return t
}

FIB_20  :: fib(20)                 // constant initialisers run at compile time
SQUARES :: squares_table()

Matrix :: fn($R: int, $C: int) -> type
    requires R > 0 && C > 0
{
    return struct { pub cells: [R * C]f64 }
}

main :: fn(sys: *System) -> int {
    m : Matrix(2, 3)
    _ = fmt.print(sys.stdout, "% % % %\n", FIB_20, #run fib(25), SQUARES[7], size_of(Matrix(2, 3)))
    _ = fmt.print(sys.stdout, "%\n", len(m.cells))
    return 0
}
