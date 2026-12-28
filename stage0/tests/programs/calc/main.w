// A small multi-module program: tokenises and evaluates "1 + 2 * 3".
io  :: import "std/io"
fmt :: import "std/fmt"
lexer :: import "lexer"
eval  :: import "eval"

main :: fn(sys: *System) -> int {
    toks : [32]lexer.Token
    n, err := lexer.tokenize("1 + 2 * 3 - 4", toks[..])
    if err != ok {
        _ = io.write_str(sys.stderr, "lex error\n")
        return 1
    }
    v, err := eval.run(toks[..n])
    if err != ok {
        _ = fmt.print(sys.stderr, "eval error: %\n", err)
        return 1
    }
    err = fmt.print(sys.stdout, "% = %\n", "1 + 2 * 3 - 4", v)
    if err != ok { return 1 }
    return 0
}

test "eval" {
    toks : [8]lexer.Token
    n, err := lexer.tokenize("2 * 5", toks[..])
    assert(err == ok && n == 3)
    v, err := eval.run(toks[..n])
    assert(err == ok && v == 10, "got %", v)
}
