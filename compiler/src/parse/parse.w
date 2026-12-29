// parse: the parser (spec §3, Appendix B) — LL(1) recursive descent over
// the token array, producing the flat AST of `ast`.
//
// Errors.  A file has at most one reported syntax error (diag.report.
// syntax_first): the first one in source order.  E0201 (unexpected token)
// stops the parse at once: the parser sets `failed`, the current token
// becomes `eof` and every routine returns promptly.  The shape checks of
// §3.2 (E0210–E0221) are made as soon as their construct is parsed; they
// do not stop the parse, and the error with the smallest position wins
// (a later E0201 can never precede an earlier shape error).
//
// [later] constructs (spec §21) are parsed in full; the parser records the
// first one of each top-level declaration in `later` so that E0001 can be
// reported for it (v0.parse.full).  Constructs whose [later]-ness needs
// types (string switches, type_info, offset_of) are left to the checker.
//
// The parser lives in two files: this one (state, errors, declarations,
// statements) and expr.w (expressions, types, function literals).
str    :: import "std/str"
vec    :: import "vec"
intern :: import "intern"
lex    :: import "lex"
ast    :: import "ast"

Tok :: lex.Tok

// The nesting limit (limit.nest.syntax; the spec's minimum is 256).
pub MAX_NESTING :: 1000

// A [later] construct found by the parser: the token at which E0001 is
// reported and what it is.
pub Later :: struct {
    pub tok:     u32
    pub what:    string
    pub checked: bool   // v0.later.checked (C variadic #foreign): an ordinary unit error
}

// The result of parsing one file.
pub Parsed :: struct {
    pub tree:     ast.Ast
    pub later:    vec.Vec(Later)
    // the syntax error, if any (err_code 0: none)
    pub err_code: int
    pub err_off:  int
    pub err_msg:  string
}

pub release :: fn(p: *Parsed, a: *Allocator) {
    ast.release(&p.tree, a)
    vec.free(&p.later, a)
}

Parser :: struct {
    toks:   []lex.Token
    lx:     *lex.Lexed
    t:      *ast.Ast
    out:    *Parsed
    a:      *Allocator      // AST storage
    ma:     *Allocator      // message strings
    names:  *intern.Interner
    pos:    int             // index of the current token
    k:      Tok             // kind of the current token (eof after a failure)
    failed: bool
    depth:  int
    stack:  vec.Vec(u32)    // scratch for list items
    ecode:  int
    eoff:   int
    emsg:   string
}

// Parses the tokens of lx (which must have no lexical error).  AST storage
// comes from `a`, error messages from `ma`.
pub parse :: fn(lx: *lex.Lexed, names: *intern.Interner, a: *Allocator, ma: *Allocator) -> Parsed {
    out := Parsed.{}
    out.tree = ast.init(a, lx.toks.n * 2 / 3)
    ps := Parser.{
        toks = lex_tokens(lx), lx = lx, t = &out.tree, out = &out, a = a, ma = ma,
        names = names, pos = 1,
    }
    p := &ps
    p.k = p.toks[1].kind
    p.out.tree.root = parse_file(p)
    vec.free(&p.stack, a)
    if p.ecode != 0 {
        out.err_code = p.ecode
        out.err_off = p.eoff
        out.err_msg = p.emsg
    }
    return out
}

lex_tokens :: fn(lx: *lex.Lexed) -> []lex.Token { return lx.toks.items[..lx.toks.n] }

// ---- tokens ------------------------------------------------------------

advance :: fn(p: *Parser) {
    if p.failed { return }
    if p.pos + 1 < len(p.toks) {
        p.pos += 1
        p.k = p.toks[p.pos].kind
    }
}

cur :: fn(p: *Parser) -> u32 { return cast(u32, p.pos) }

// The kind of the token after the current one.
peek :: fn(p: *Parser) -> Tok {
    if p.failed || p.pos + 1 >= len(p.toks) { return .eof }
    return p.toks[p.pos + 1].kind
}

is_auto_semi :: fn(p: *Parser) -> bool {
    return p.k == .semi && (p.toks[p.pos].flags & lex.AUTO) != 0
}

// The name id of identifier token t.
name_of :: fn(p: *Parser, t: u32) -> u32 { return p.toks[t].aux }

// ---- errors ------------------------------------------------------------

record :: fn(p: *Parser, code: int, tok: u32, msg: string) {
    off := cast(int, p.toks[tok].pos)
    if p.ecode == 0 || off < p.eoff {
        p.ecode = code
        p.eoff = off
        p.emsg = msg
    }
}

// E0201 at the current token; stops the parse.
fail :: fn(p: *Parser, msg: string) {
    if p.failed { return }
    record(p, 201, cur(p), msg)
    p.failed = true
    p.k = .eof
}

// E0201 "expected WHAT, found X" at the current token.
expected :: fn(p: *Parser, what: string) {
    if p.failed { return }
    b := str.builder(p.ma)
    _ = str.append(&b, "expected ")
    _ = str.append(&b, what)
    _ = str.append(&b, ", found ")
    _ = str.append(&b, found_name(p))
    fail(p, str.finish(&b))
}

found_name :: fn(p: *Parser) -> string {
    if p.k == .semi && is_auto_semi(p) { return "end of line" }
    return lex.kind_name(p.k)
}

// A shape error (E021x) at token tok; parsing continues.
shape :: fn(p: *Parser, code: int, tok: u32, msg: string) {
    if p.failed { return }
    record(p, code, tok, msg)
}

expect :: fn(p: *Parser, k: Tok, what: string) -> u32 {
    t := cur(p)
    if p.k != k {
        expected(p, what)
        return 0
    }
    advance(p)
    return t
}

// Records a [later] construct at token t (v0.parse.full: each one is
// reported, E0001 at its first token).
later :: fn(p: *Parser, t: u32, what: string) {
    if p.failed { return }
    vec.push(&p.out.later, p.a, Later.{ tok = t, what = what })
}

enter :: fn(p: *Parser) -> bool {
    p.depth += 1
    if p.depth > MAX_NESTING && !p.failed {
        record(p, 290, cur(p), "nesting too deep")
        p.failed = true
        p.k = .eof
    }
    return !p.failed
}

leave :: fn(p: *Parser) { p.depth -= 1 }

// ---- nodes -------------------------------------------------------------

node :: fn(p: *Parser, k: ast.Kind, tok: u32, a: u32, b: u32, c: u32) -> u32 {
    return ast.add(p.t, p.a, ast.Node.{ kind = k, tok = tok, a = a, b = b, c = c })
}

node_op :: fn(p: *Parser, k: ast.Kind, op: Tok, tok: u32, a: u32, b: u32) -> u32 {
    return ast.add(p.t, p.a, ast.Node.{ kind = k, op = op, tok = tok, a = a, b = b })
}

set_flags :: fn(p: *Parser, n: u32, f: u16) {
    if n != 0 { p.t.nodes.items[n].flags |= f }
}

kind_of :: fn(p: *Parser, n: u32) -> ast.Kind { return p.t.nodes.items[n].kind }

push :: fn(p: *Parser, n: u32) { vec.push(&p.stack, p.a, n) }

mark :: fn(p: *Parser) -> int { return p.stack.n }

list :: fn(p: *Parser, from: int) -> u32 { return ast.make_list(p.t, p.a, &p.stack, from) }

first_tok :: fn(p: *Parser, n: u32) -> u32 { return ast.first_token(p.t, n) }

// ---- declarations ------------------------------------------------------

// File = { [ TopDecl ] ";" } .
parse_file :: fn(p: *Parser) -> u32 {
    from := mark(p)
    while !p.failed {
        if p.k == .semi {
            advance(p)
            continue
        }
        if p.k == .eof { break }
        d := top_decl(p)
        if p.failed { break }
        push(p, d)
        if p.k == .eof { break }
        if p.k != .semi {
            expected(p, "';' or a new line after the declaration")
            break
        }
        advance(p)
    }
    return node(p, .file, 0, list(p, from), 0, 0)
}

// TopDecl = [ "pub" ] IDENT ConstRest | TestDecl | InsertDecl .
top_decl :: fn(p: *Parser) -> u32 {
    if p.k == .kw_test { return test_decl(p) }
    if p.k == .d_insert {
        t := cur(p)
        later(p, t, "'#insert' is not supported")
        advance(p)
        e := expr(p, false)
        return node(p, .insert, t, e, 0, 0)
    }
    is_pub := false
    if p.k == .kw_pub {
        is_pub = true
        advance(p)
    }
    if p.k != .ident {
        if is_pub {
            expected(p, "a declaration name after 'pub'")
        } else {
            expected(p, "a declaration")
        }
        return 0
    }
    name := cur(p)
    advance(p)
    d: u32 = 0
    if p.k == .coloncolon {
        advance(p)
        v := expr(p, false)
        d = node(p, .const_decl, name, 0, v, 0)
    } else if p.k == .colon {
        advance(p)
        ty := expr(p, true)
        if p.k == .colon {
            advance(p)
            v := expr(p, false)
            d = node(p, .const_decl, name, ty, v, 0)
        } else if p.k == .assign {
            shape(p, 221, name, "module-level variables do not exist; use a constant (X :: e or X : T : e)")
            advance(p)
            v := expr(p, false)
            d = node(p, .var_decl, name, ty, v, 0)
        } else if p.k == .semi || p.k == .eof {
            shape(p, 221, name, "module-level variables do not exist; use a constant (X :: e or X : T : e)")
            d = node(p, .var_decl, name, ty, 0, 0)
        } else {
            expected(p, "':' and the value of the constant")
            return 0
        }
    } else {
        expected(p, "'::' or ':' after the declaration name")
        return 0
    }
    if is_pub { set_flags(p, d, ast.PUB) }
    return d
}

// TestDecl = "test" STRING [ "(" [ Param ] ")" ] Block .
test_decl :: fn(p: *Parser) -> u32 {
    advance(p)
    name := expect(p, .string_lit, "the test name (a string literal)")
    prm: u32 = 0
    parens := false
    if p.k == .lparen {
        parens = true
        advance(p)
        if p.k != .rparen { prm = param(p) }
        _ = expect(p, .rparen, "')'")
    }
    body := block(p)
    n := node(p, .test_decl, name, prm, body, 0)
    if parens { set_flags(p, n, ast.PARENS) }
    return n
}

// ---- statements --------------------------------------------------------

// Block = "{" StmtList "}" .
block :: fn(p: *Parser) -> u32 {
    t := cur(p)
    if p.k != .lbrace {
        expected(p, "'{'")
        return 0
    }
    if !enter(p) { return 0 }
    advance(p)
    from := mark(p)
    stmt_list(p)
    l := list(p, from)
    close := cur(p)
    if p.k != .rbrace {
        expected(p, "'}'")
        leave(p)
        return 0
    }
    advance(p)
    leave(p)
    return node(p, .block, t, l, close, 0)
}

// StmtList = [ Stmt ] { ";" [ Stmt ] } ; pushes the statements.
stmt_list :: fn(p: *Parser) {
    need_sep := false
    while !p.failed {
        if p.k == .semi {
            advance(p)
            need_sep = false
            continue
        }
        if need_sep || !starts_stmt(p.k) { break }
        s := stmt(p)
        if p.failed { break }
        push(p, s)
        need_sep = true
    }
}

starts_stmt :: fn(k: Tok) -> bool {
    switch k {
    case .lbrace, .kw_if, .kw_while, .kw_for, .kw_parallel, .kw_switch, .kw_return,
         .kw_break, .kw_continue, .kw_defer, .kw_unsafe, .d_unchecked, .d_insert,
         .kw_assert, .kw_audit, .d_zone, .d_count:
        return true
    else:
        return starts_expr(k)
    }
}

stmt :: fn(p: *Parser) -> u32 {
    t := cur(p)
    switch p.k {
    case .lbrace:
        return block(p)
    case .kw_if:
        return if_stmt(p)
    case .kw_while:
        return while_stmt(p)
    case .kw_for:
        return for_stmt(p)
    case .kw_parallel:
        return parallel_stmt(p)
    case .kw_switch:
        return switch_stmt(p)
    case .kw_return:
        advance(p)
        l: u32 = 0
        if starts_expr(p.k) {
            from := mark(p)
            expr_list(p)
            l = list(p, from)
        }
        return node(p, .return_stmt, t, l, 0, 0)
    case .kw_break, .kw_continue:
        k := ast.Kind.break_stmt
        if p.k == .kw_continue { k = .continue_stmt }
        advance(p)
        label: u32 = 0
        if p.k == .ident {
            label = cur(p)
            advance(p)
        }
        return node(p, k, t, label, 0, 0)
    case .kw_defer:
        advance(p)
        s: u32 = 0
        if p.k == .lbrace {
            s = block(p)
        } else if starts_expr(p.k) {
            s = simple_stmt(p)
        } else {
            expected(p, "a block or a simple statement after 'defer'")
            return 0
        }
        return node(p, .defer_stmt, t, s, 0, 0)
    case .kw_unsafe:
        advance(p)
        b := block(p)
        return node(p, .unsafe_block, t, b, 0, 0)
    case .d_unchecked:
        later(p, t, "'#unchecked' blocks are not supported")
        advance(p)
        b := block(p)
        return node(p, .unchecked, t, b, 0, 0)
    case .d_insert:
        later(p, t, "'#insert' is not supported")
        advance(p)
        e := expr(p, false)
        return node(p, .insert, t, e, 0, 0)
    case .kw_assert, .kw_audit:
        return assert_stmt(p)
    case .d_zone:
        advance(p)
        name := expr(p, false)
        b := block(p)
        return node(p, .zone_stmt, t, name, b, 0)
    case .d_count:
        advance(p)
        name := expr(p, false)
        v: u32 = 0
        if p.k == .comma {
            advance(p)
            v = expr(p, false)
        }
        return node(p, .count_stmt, t, name, v, 0)
    else:
        return simple_stmt(p)
    }
}

// ExprList = Expr { "," Expr } [ "," ] ; pushes the expressions.
expr_list :: fn(p: *Parser) {
    push(p, expr(p, false))
    while p.k == .comma && !p.failed {
        advance(p)
        if !starts_expr(p.k) { break }
        push(p, expr(p, false))
    }
}

is_assign_op :: fn(k: Tok) -> bool {
    switch k {
    case .plus_assign, .minus_assign, .star_assign, .slash_assign, .percent_assign,
         .plus_wrap_assign, .minus_wrap_assign, .star_wrap_assign,
         .amp_assign, .pipe_assign, .caret_assign, .shl_assign, .shr_assign:
        return true
    else:
        return false
    }
}

// SimpleStmt = ExprList [ SimpleTail ] (the cover grammar; shapes checked
// here, spec syn.simple.shape).
simple_stmt :: fn(p: *Parser) -> u32 {
    from := mark(p)
    expr_list(p)
    count := p.stack.n - from
    first := p.stack.items[from]
    if p.failed {
        p.stack.n = from
        return 0
    }
    t := cur(p)
    switch p.k {
    case .define:
        for i in from..p.stack.n {
            e := p.stack.items[i]
            if kind_of(p, e) != .ident {
                shape(p, 211, first_tok(p, e), "the left side of ':=' must be identifiers")
                break
            }
        }
        lhs := list(p, from)
        advance(p)
        f2 := mark(p)
        if !starts_expr(p.k) {
            expected(p, "an expression after ':='")
            return 0
        }
        expr_list(p)
        return node(p, .define, t, lhs, list(p, f2), 0)
    case .assign:
        lhs := list(p, from)
        advance(p)
        f2 := mark(p)
        if !starts_expr(p.k) {
            expected(p, "an expression after '='")
            return 0
        }
        expr_list(p)
        return node(p, .assign, t, lhs, list(p, f2), 0)
    case .coloncolon:
        name := single_left(p, from, count, "a local constant")
        advance(p)
        v := expr(p, false)
        return node(p, .const_decl, name, 0, v, 0)
    case .colon:
        advance(p)
        if p.k == .kw_while || p.k == .kw_for || p.k == .kw_parallel {
            label := single_left(p, from, count, "a loop label")
            loop: u32 = 0
            if p.k == .kw_while {
                loop = while_stmt(p)
            } else if p.k == .kw_for {
                loop = for_stmt(p)
            } else {
                loop = parallel_stmt(p)
                if loop != 0 && p.t.nodes.items[loop].b == 0 {
                    shape(p, 215, label, "a label is permitted only on a parallel loop, not on a task block")
                }
            }
            return node(p, .labeled, label, loop, 0, 0)
        }
        name := single_left(p, from, count, "a variable or constant declaration")
        ty := expr(p, true)
        if p.k == .assign {
            advance(p)
            v := expr(p, false)
            return node(p, .var_decl, name, ty, v, 0)
        }
        if p.k == .colon {
            advance(p)
            v := expr(p, false)
            return node(p, .const_decl, name, ty, v, 0)
        }
        return node(p, .var_decl, name, ty, 0, 0)
    else:
        if is_assign_op(p.k) {
            op := p.k
            if count > 1 {
                shape(p, 212, first_tok(p, p.stack.items[from + 1]), "a compound assignment has exactly one target")
            }
            p.stack.n = from
            advance(p)
            v := expr(p, false)
            return node_op(p, .op_assign, op, t, first, v)
        }
        // an expression statement: exactly one expression, a call
        if count != 1 || kind_of(p, first) != .call {
            shape(p, 210, first_tok(p, first), "only a call can be used as a statement")
        }
        p.stack.n = from
        return node(p, .expr_stmt, first_tok(p, first), first, 0, 0)
    }
}

// The single IDENT on the left of `::`, `:` or a label (E0212/E0213);
// returns its token and pops the left side.
single_left :: fn(p: *Parser, from: int, count: int, what: string) -> u32 {
    first := p.stack.items[from]
    if count > 1 {
        shape(p, 212, first_tok(p, p.stack.items[from + 1]), "only one name may be declared here")
    } else if kind_of(p, first) != .ident {
        shape(p, 213, first_tok(p, first), "the left side must be a name")
    }
    p.stack.n = from
    return first_tok(p, first)
}

// Cond = Expr [ ":=" Expr ] .
cond :: fn(p: *Parser) -> u32 {
    e := expr(p, false)
    if p.k != .define || p.failed { return e }
    if kind_of(p, e) != .ident {
        shape(p, 214, first_tok(p, e), "the left side of ':=' in a condition must be a name")
    }
    advance(p)
    v := expr(p, false)
    return node(p, .cond_bind, first_tok(p, e), v, 0, 0)
}

// IfStmt = "if" Cond Block [ "else" ( IfStmt | Block ) ] .
if_stmt :: fn(p: *Parser) -> u32 {
    t := cur(p)
    if !enter(p) { return 0 }
    advance(p)
    c := cond(p)
    then := block(p)
    els: u32 = 0
    if p.k == .kw_else {
        advance(p)
        if p.k == .kw_if {
            els = if_stmt(p)
        } else if p.k == .lbrace {
            els = block(p)
        } else {
            expected(p, "'if' or '{' after 'else'")
        }
    }
    leave(p)
    return node(p, .if_stmt, t, c, then, els)
}

// WhileStmt = "while" Cond Block .
while_stmt :: fn(p: *Parser) -> u32 {
    t := cur(p)
    advance(p)
    c := cond(p)
    body := block(p)
    return node(p, .while_stmt, t, c, body, 0)
}

// ForHead = [ "&" ] IDENT [ "," IDENT ] "in" Expr [ ".." Expr ] .
for_head :: fn(p: *Parser) -> u32 {
    is_ref := false
    if p.k == .amp {
        is_ref = true
        advance(p)
    }
    n1 := expect(p, .ident, "a loop variable name")
    n2: u32 = 0
    if p.k == .comma {
        advance(p)
        n2 = expect(p, .ident, "a second loop variable name")
    }
    _ = expect(p, .kw_in, "'in'")
    seq := expr(p, false)
    hi: u32 = 0
    if p.k == .dotdot {
        advance(p)
        hi = expr(p, false)
    }
    h := node(p, .for_head, n1, n2, seq, hi)
    if is_ref { set_flags(p, h, ast.REF) }
    return h
}

// ForStmt = "for" ForHead Block .
for_stmt :: fn(p: *Parser) -> u32 {
    t := cur(p)
    advance(p)
    h := for_head(p)
    body := block(p)
    return node(p, .for_stmt, t, h, body, 0)
}

// ParallelStmt = "parallel" "(" Expr ")" ( "for" ForHead { Reduction }
//                [ WorkerClause ] Block | [ WorkerClause ] Block ) .   [later]
parallel_stmt :: fn(p: *Parser) -> u32 {
    t := cur(p)
    later(p, t, "'parallel' statements are not supported")
    advance(p)
    _ = expect(p, .lparen, "'(' after 'parallel'")
    pool := expr(p, false)
    _ = expect(p, .rparen, "')'")
    head: u32 = 0
    from := mark(p)
    if p.k == .kw_for {
        advance(p)
        head = for_head(p)
        while p.k == .kw_reduce && !p.failed {
            rt := cur(p)
            advance(p)
            _ = expect(p, .lparen, "'(' after 'reduce'")
            op := cur(p)
            switch p.k {
            case .plus, .star, .amp, .pipe, .caret:
                advance(p)
            case .ident:
                id := name_of(p, op)
                nm := intern.name(p.names, id)
                if nm != "min" && nm != "max" {
                    shape(p, 216, op, "a reduction operator is one of + * & | ^ min max")
                }
                advance(p)
            else:
                expected(p, "a reduction operator (+ * & | ^ min max)")
            }
            _ = expect(p, .rparen, "')'")
            v := expect(p, .ident, "the name of the reduction variable")
            push(p, node(p, .reduction, rt, op, v, 0))
        }
    } else if p.k != .kw_worker && p.k != .lbrace {
        expected(p, "'for', 'worker' or '{' after 'parallel(...)'")
        return 0
    }
    reductions := list(p, from)
    wk: u32 = 0
    if p.k == .kw_worker {
        wt := cur(p)
        advance(p)
        _ = expect(p, .lparen, "'(' after 'worker'")
        name := expect(p, .ident, "the worker variable name")
        _ = expect(p, .comma, "','")
        scratch := expr(p, false)
        _ = expect(p, .rparen, "')'")
        wk = node(p, .worker_clause, wt, name, scratch, 0)
    }
    body := block(p)
    rec := ast.make_record(p.t, p.a, body, wk, reductions)
    return node(p, .parallel_stmt, t, pool, head, rec)
}

// SwitchStmt = "switch" Expr "{" { CaseClause } "}" .
// CaseClause = ( "case" ExprList | "else" ) ":" StmtList .
switch_stmt :: fn(p: *Parser) -> u32 {
    t := cur(p)
    if !enter(p) { return 0 }
    advance(p)
    operand := expr(p, false)
    _ = expect(p, .lbrace, "'{' after the switch operand")
    from := mark(p)
    while !p.failed && (p.k == .kw_case || p.k == .kw_else) {
        ct := cur(p)
        values: u32 = 0
        is_else := p.k == .kw_else
        advance(p)
        if !is_else {
            f2 := mark(p)
            if !starts_expr(p.k) {
                expected(p, "a case value")
                break
            }
            expr_list(p)
            values = list(p, f2)
        }
        _ = expect(p, .colon, "':' after the case")
        f3 := mark(p)
        stmt_list(p)
        body := list(p, f3)
        c := node(p, .case_clause, ct, values, body, 0)
        if is_else { set_flags(p, c, ast.ELSE) }
        push(p, c)
    }
    clauses := list(p, from)
    if p.k != .rbrace {
        expected(p, "'case', 'else' or '}'")
        leave(p)
        return 0
    }
    advance(p)
    leave(p)
    return node(p, .switch_stmt, t, operand, clauses, 0)
}

// AssertStmt = ( "assert" | "audit" ) "(" Expr [ "," STRING { "," Expr } ] [ "," ] ")" .
assert_stmt :: fn(p: *Parser) -> u32 {
    t := cur(p)
    is_audit := p.k == .kw_audit
    advance(p)
    _ = expect(p, .lparen, "'(' after 'assert'")
    c := expr(p, false)
    msg: u32 = 0
    from := mark(p)
    if p.k == .comma {
        advance(p)
        if p.k == .string_lit {
            msg = cur(p)
            advance(p)
            while p.k == .comma && !p.failed {
                advance(p)
                if p.k == .rparen { break }
                push(p, expr(p, false))
            }
        } else if p.k != .rparen {
            expected(p, "the message (a string literal) or ')'")
        }
    }
    args := list(p, from)
    _ = expect(p, .rparen, "')'")
    n := node(p, .assert_stmt, t, c, msg, args)
    if is_audit { set_flags(p, n, ast.AUDIT) }
    return n
}
