lexer :: import "lexer"

pub Syntax :: error "syntax error"

Parser :: struct {
    toks: []lexer.Token
    pos:  int
}

valid_pos :: fn(p: *Parser) -> bool { return p.pos >= 0 && p.pos <= len(p.toks) }

next_is :: fn(p: *Parser, k: lexer.Kind) -> bool {
    return p.pos < len(p.toks) && p.toks[p.pos].kind == k
}

number :: fn(p: *Parser) -> (i64, Error)
    requires valid_pos(p)
{
    if !next_is(p, .number) { return _, Syntax }
    v := p.toks[p.pos].value
    p.pos += 1
    return v, ok
}

term :: fn(p: *Parser) -> (i64, Error) {
    v, err := number(p)
    if err != ok { return _, err }
    while next_is(p, .star) {
        p.pos += 1
        w : i64 = 0
        w, err = number(p)
        if err != ok { return _, err }
        v *= w
    }
    return v, ok
}

pub run :: fn(toks: []lexer.Token) -> (i64, Error) {
    p := Parser.{ toks = toks }
    v, err := term(&p)
    if err != ok { return _, err }
    while next_is(&p, .plus) || next_is(&p, .minus) {
        neg := next_is(&p, .minus)
        p.pos += 1
        w : i64 = 0
        w, err = term(&p)
        if err != ok { return _, err }
        if neg { v -= w } else { v += w }
    }
    if p.pos != len(toks) { return _, Syntax }
    return v, ok
}
