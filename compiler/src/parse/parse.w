// parse: the parser (spec §3, Appendix B) — LL(1) recursive descent over
// the token array, producing the flat AST of `ast`.
//
// Errors.  A file has at most one reported syntax error (diag.report.
// syntax_first): the first one in source order.  E0201 (unexpected token)
// stops the parse at once: the parser sets `failed`, the current token
// becomes `eof` and every routine returns promptly.  The shape checks of
// §3.2 (E0210–E0225) are made as soon as their construct is parsed; they
// do not stop the parse, and the error with the smallest position wins
// (a later E0201 can never precede an earlier shape error).
//
// [later] constructs (spec §0.2, conf.parse.full) are parsed in full; the parser records the
// first one of the file in `later`, where E0001 is reported for it
// (conf.later.report).  Constructs whose [later]-ness needs types (string
// switches, type_info, offset_of, C variadic #foreign) are left to the
// checker.
//
// Quotes (§24.2): `in_quote` is set inside a quote (outside the operands of
// its unquotes), for E0222 and E0223.  A list splice `$(..e)` must be an
// item of a list (syn.unquote.list): each one is kept in `splices` until
// the list that contains it as an item accepts it; those left at the end
// are E0225.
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

// The result of parsing one file.
pub Parsed :: struct {
    pub tree:     ast.Ast
    pub later:    u32       // the first token of the file's first [later] construct (0: none)
    pub later_what: string  // what it is
    // the syntax error, if any (err_code 0: none)
    pub err_code: int
    pub err_off:  int
    pub err_msg:  string
}

pub release :: fn(p: *Parsed, a: *Allocator) {
    ast.release(&p.tree, a)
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
    in_quote: bool
    splices: vec.Vec(u32)   // list splices not (yet) accepted as list items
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
    for s in p.splices.items[..p.splices.n] {
        record(p, 225, p.t.nodes.items[s].tok + 1, "a list splice $(..e) can only be an item of a list")
    }
    vec.free(&p.stack, a)
    vec.free(&p.splices, a)
    if p.ecode != 0 {
        out.err_code = p.ecode
        out.err_off = p.eoff
        out.err_msg = p.emsg
    }
    return out
}

// Parses the tokens of lx as one Expr (list false) or one QuoteList (list
// true) up to the end (spec code.ast.parse, ast.parse_expr / parse_list):
// `tree.root` is the expression node, or the list of the items.  A [later]
// construct is reported as a syntax error.
pub parse_code :: fn(lx: *lex.Lexed, names: *intern.Interner, as_list: bool, a: *Allocator, ma: *Allocator) -> Parsed {
    out := Parsed.{}
    out.tree = ast.init(a, lx.toks.n * 2 / 3)
    ps := Parser.{
        toks = lex_tokens(lx), lx = lx, t = &out.tree, out = &out, a = a, ma = ma,
        names = names, pos = 1,
    }
    p := &ps
    p.k = p.toks[1].kind
    if as_list {
        from := mark(p)
        quote_list(p)
        p.out.tree.root = list(p, from)
    } else {
        while p.k == .semi { advance(p) }
        p.out.tree.root = expr(p, false)
    }
    while p.k == .semi { advance(p) }
    if p.k != .eof { expected(p, "the end of the text") }
    for s in p.splices.items[..p.splices.n] {
        record(p, 225, p.t.nodes.items[s].tok + 1, "a list splice $(..e) can only be an item of a list")
    }
    if p.ecode == 0 && out.later != 0 { record(p, 1, out.later, out.later_what) }
    vec.free(&p.stack, a)
    vec.free(&p.splices, a)
    if p.ecode != 0 {
        out.err_code = p.ecode
        out.err_off = p.eoff
        out.err_msg = p.emsg
    }
    return out
}

// Parses the tokens of lx, the text of a command-line `--lint-add=EXPR`
// (spec lint.add), as one Expr up to the end: `tree.root` is a file whose
// one item is a lint_decl of that expression, located at its first token.
pub parse_lint_add :: fn(lx: *lex.Lexed, names: *intern.Interner, a: *Allocator, ma: *Allocator) -> Parsed {
    out := Parsed.{}
    out.tree = ast.init(a, lx.toks.n * 2 / 3 + 4)
    ps := Parser.{
        toks = lex_tokens(lx), lx = lx, t = &out.tree, out = &out, a = a, ma = ma,
        names = names, pos = 1,
    }
    p := &ps
    p.k = p.toks[1].kind
    while p.k == .semi { advance(p) }
    t := cur(p)
    from := mark(p)
    if p.k == .eof {
        expected(p, "a lint expression")
    } else {
        e := expr(p, false)
        push(p, node(p, .lint_decl, t, e, 0, 0))
    }
    while p.k == .semi { advance(p) }
    if p.k != .eof { expected(p, "the end of the expression") }
    p.out.tree.root = node(p, .file, 0, list(p, from), 0, 0)
    for s in p.splices.items[..p.splices.n] {
        record(p, 225, p.t.nodes.items[s].tok + 1, "a list splice $(..e) can only be an item of a list")
    }
    vec.free(&p.stack, a)
    vec.free(&p.splices, a)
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

// E0201 at token t (before the current one); stops the parse.
fail_at :: fn(p: *Parser, t: u32, msg: string) {
    if p.failed { return }
    record(p, 201, t, msg)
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

// Records a [later] construct at its first token t (conf.later.report: the
// file's first one is reported, E0001).
later :: fn(p: *Parser, t: u32, what: string) {
    if p.failed || p.out.later != 0 { return }
    p.out.later = t
    p.out.later_what = what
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

// ---- names, quotes and tags ---------------------------------------------

// Is n a list splice?
is_splice :: fn(p: *Parser, n: u32) -> bool {
    return n != 0 && kind_of(p, n) == .unquote && (p.t.nodes.items[n].flags & ast.SPLICE) != 0
}

// Item n of a list: a list splice is valid there (syn.unquote.list).
accept :: fn(p: *Parser, n: u32) {
    if !is_splice(p, n) { return }
    i := p.splices.n - 1
    while i >= 0 {
        if p.splices.items[i] == n {
            p.splices.items[i] = p.splices.items[p.splices.n - 1]
            p.splices.n -= 1
            return
        }
        i -= 1
    }
}

// Can expression n stand where a shape requires an IDENT?  An IDENT, or
// an unquote without `..` (syn.simple.shape).
is_name :: fn(p: *Parser, n: u32) -> bool {
    if n == 0 { return false }
    k := kind_of(p, n)
    return k == .ident || k == .unquote && (p.t.nodes.items[n].flags & ast.SPLICE) == 0
}

// Name = IDENT | Unquote: the token of the name (for an unquote, its `$(`).
name_tok :: fn(p: *Parser, what: string) -> u32 {
    if p.k == .unquote {
        t := cur(p)
        _ = unquote(p)
        return t
    }
    return expect(p, .ident, what)
}

// Str = STRING | Unquote.
str_tok :: fn(p: *Parser, what: string) -> u32 {
    if p.k == .unquote {
        t := cur(p)
        _ = unquote(p)
        return t
    }
    return expect(p, .string_lit, what)
}

// Unquote = "$(" [ ".." ] Expr ")" .  Its operand is not part of the quote.
unquote :: fn(p: *Parser) -> u32 {
    t := cur(p)
    if !p.in_quote { shape(p, 222, t, "an unquote $(...) can only appear inside #quote") }
    advance(p)
    flags: u16 = 0
    if p.k == .dotdot {
        flags = ast.SPLICE
        advance(p)
    }
    if !enter(p) { return 0 }
    saved := p.in_quote
    p.in_quote = false
    e := expr(p, false)
    p.in_quote = saved
    _ = expect(p, .rparen, "')'")
    leave(p)
    n := node(p, .unquote, t, e, 0, 0)
    set_flags(p, n, flags)
    vec.push(&p.t.unquotes, p.a, n)
    if flags != 0 { vec.push(&p.splices, p.a, n) }
    return n
}

// Quote = "#quote" ( "(" Expr ")" | "{" QuoteList "}" ) .
quote :: fn(p: *Parser) -> u32 {
    t := cur(p)
    if p.in_quote { shape(p, 223, t, "quotes cannot be nested") }
    advance(p)
    if !enter(p) { return 0 }
    saved := p.in_quote
    p.in_quote = true
    n: u32 = 0
    if p.k == .lparen {
        advance(p)
        e := expr(p, false)
        _ = expect(p, .rparen, "')'")
        n = node(p, .quote, t, e, 0, 0)
    } else if p.k == .lbrace {
        advance(p)
        from := mark(p)
        quote_list(p)
        l := list(p, from)
        _ = expect(p, .rbrace, "'}'")
        n = node(p, .quote, t, l, 0, 0)
        set_flags(p, n, ast.LIST)
    } else {
        expected(p, "'(' or '{' after '#quote'")
    }
    p.in_quote = saved
    leave(p)
    return n
}

// QuoteList = [ QuoteItem ] { ";" [ QuoteItem ] } ;
// QuoteItem = Stmt | "pub" Name ConstRest | TestDecl | TagItem | CaseClause .
// Pushes the items.  After a case clause only another one can follow
// (its statements end at case, else or '}', syn.case.end).
quote_list :: fn(p: *Parser) {
    tg := Tags.{}
    need_sep := false
    after_case := false
    while !p.failed {
        if p.k == .semi {
            advance(p)
            need_sep = false
            continue
        }
        if need_sep || after_case && p.k != .kw_case && p.k != .kw_else && p.k != .d_tag { break }
        n: u32 = 0
        if p.k == .d_tag {
            tag_item(p, &tg)
            need_sep = true
            continue
        } else if p.k == .kw_pub {
            n = module_const(p)
        } else if p.k == .kw_test {
            n = test_decl(p)
        } else if p.k == .kw_case || p.k == .kw_else {
            n = case_clause(p)
            after_case = true
        } else if starts_stmt(p.k) {
            n = stmt(p)
        } else {
            break
        }
        if p.failed { break }
        tagged(p, &tg, n)
        push(p, n)
        need_sep = !after_case
    }
    tags_end(p, &tg)
}

// A run of TagItems waiting for the item they apply to (syn.tag.target):
// their expressions are on the stack from `from`; `first` is the first
// `#tag` (0: no run).
Tags :: struct {
    first: u32
    from:  int
}

// TagItem = "#tag" Expr .
tag_item :: fn(p: *Parser, tg: *Tags) {
    t := cur(p)
    if tg.first == 0 {
        tg.first = t
        tg.from = mark(p)
    }
    advance(p)
    push(p, expr(p, false))
}

// Item n follows the pending tags, if any: they apply to it if it is an
// item a tag can apply to, else E0224.
tagged :: fn(p: *Parser, tg: *Tags, n: u32) {
    if tg.first == 0 { return }
    l := list(p, tg.from)
    k := ast.Kind.null
    if n != 0 { k = kind_of(p, n) }
    switch k {
    case .const_decl:
        p.t.nodes.items[n].c = l
    case .field, .member, .variant:
        p.t.nodes.items[n].b = l
    case .case_clause:
        p.t.nodes.items[n].c = l
    else:
        shape(p, 224, tg.first, "a #tag must be followed by a constant declaration, field, member, variant or case clause")
    }
    tg.first = 0
}

// The end of a list: pending tags apply to nothing (E0224).
tags_end :: fn(p: *Parser, tg: *Tags) {
    if tg.first == 0 { return }
    shape(p, 224, tg.first, "a #tag must be followed by an item it applies to")
    p.stack.n = tg.from
    tg.first = 0
}

// ---- declarations ------------------------------------------------------

// File = { [ TopDecl ] ";" } .
parse_file :: fn(p: *Parser) -> u32 {
    from := mark(p)
    tg := Tags.{}
    while !p.failed {
        if p.k == .semi {
            advance(p)
            continue
        }
        if p.k == .eof { break }
        if p.k == .d_tag {
            tag_item(p, &tg)
        } else {
            d := top_decl(p)
            if p.failed { break }
            tagged(p, &tg, d)
            push(p, d)
        }
        if p.k == .eof { break }
        if p.k != .semi {
            expected(p, "';' or a new line after the declaration")
            break
        }
        advance(p)
    }
    tags_end(p, &tg)
    return node(p, .file, 0, list(p, from), 0, 0)
}

// TopDecl = [ "pub" ] Name ConstRest | TestDecl | InsertDecl | MacroCall
//         | TagItem | LintDecl  (TagItem: in parse_file) .
top_decl :: fn(p: *Parser) -> u32 {
    t := cur(p)
    switch p.k {
    case .kw_test:
        return test_decl(p)
    case .d_insert:
        // InsertDecl = "#insert" Expr .
        advance(p)
        e := expr(p, false)
        return node(p, .insert, t, e, 0, 0)
    case .at:
        return macro_call(p)
    case .d_lint:
        // LintDecl = "#lint" Expr .
        advance(p)
        e := expr(p, false)
        return node(p, .lint_decl, t, e, 0, 0)
    else:
        return module_const(p)
    }
}

// [ "pub" ] Name ConstRest (a module-scope constant, or a `pub` one in a quote).
module_const :: fn(p: *Parser) -> u32 {
    is_pub := false
    if p.k == .kw_pub {
        is_pub = true
        advance(p)
    }
    if p.k != .ident && p.k != .unquote {
        if is_pub {
            expected(p, "a declaration name after 'pub'")
        } else {
            expected(p, "a declaration")
        }
        return 0
    }
    name := name_tok(p, "")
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

// TestDecl = "test" Str [ "(" [ Param ] ")" ] Block .
test_decl :: fn(p: *Parser) -> u32 {
    advance(p)
    name := str_tok(p, "the test name (a string literal)")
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
         .kw_break, .kw_continue, .kw_defer, .kw_unsafe, .d_unchecked,
         .kw_assert, .kw_audit:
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
        if p.k == .ident || p.k == .unquote { label = name_tok(p, "") }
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
    case .kw_assert, .kw_audit:
        return assert_stmt(p)
    else:
        return simple_stmt(p)
    }
}

// ExprList = Expr { "," Expr } [ "," ] ; pushes the expressions.
expr_list :: fn(p: *Parser) {
    while true {
        e := expr(p, false)
        accept(p, e)
        push(p, e)
        if p.k != .comma || p.failed { break }
        advance(p)
        if !starts_expr(p.k) { break }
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

// SimpleStmt = ExprList [ SimpleTail | Block ] (the cover grammar; shapes
// checked here, spec syn.simple.shape).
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
            if !is_name(p, e) {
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
        n := p.stack.n - f2
        return else_tail(p, node(p, .define, t, lhs, list(p, f2), 0), n == 1, "a single value on the right of ':='")
    case .assign:
        lhs := list(p, from)
        advance(p)
        f2 := mark(p)
        if !starts_expr(p.k) {
            expected(p, "an expression after '='")
            return 0
        }
        expr_list(p)
        n := p.stack.n - f2
        return else_tail(p, node(p, .assign, t, lhs, list(p, f2), 0), n == 1, "a single value on the right of '='")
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
        // an expression statement: exactly one expression, a call (or a
        // macro invocation, #insert or unquote)
        k := kind_of(p, first)
        if count != 1 || k != .call && k != .macro_call && k != .insert && k != .unquote {
            shape(p, 210, first_tok(p, first), "only a call can be used as a statement")
        }
        p.stack.n = from
        if p.k == .lbrace {
            // ExprList Block: a trailing block argument of an invocation
            if count != 1 || k != .macro_call {
                fail(p, "a block can follow only a macro invocation")
                return 0
            }
            p.t.nodes.items[first].c = block(p)
            return node(p, .expr_stmt, first_tok(p, first), first, 0, 0)
        }
        if p.k == .kw_else && count == 1 && k != .call {
            shape(p, 210, first_tok(p, first), "only a call can have an else clause")
        }
        return else_tail(p, node(p, .expr_stmt, first_tok(p, first), first, 0, 0), count == 1, "a single call")
    }
}

// [ OrElse ] after statement s (syn.else.shape): OrElse = "else" ( [ Name
// [ "," Name ] ] Block | "return" [ "." Name ] ) .  `single` says whether
// s may have one: `what` is what it needs otherwise.
else_tail :: fn(p: *Parser, s: u32, single: bool, what: string) -> u32 {
    if p.k != .kw_else || p.failed { return s }
    t := cur(p)
    if !single {
        b := str.builder(p.ma)
        _ = str.append(&b, "an else clause needs ")
        _ = str.append(&b, what)
        fail(p, str.finish(&b))
        return 0
    }
    advance(p)
    from := mark(p)
    if p.k == .kw_return {
        // else return [.v] (stmt.else.return): located at `return`
        t = cur(p)
        advance(p)
        if p.k == .dot {
            advance(p)
            push(p, else_name(p, "a variant name after '.'"))
        }
        n := node(p, .or_else, t, s, 0, list(p, from))
        set_flags(p, n, ast.RETURN)
        return n
    }
    if p.k != .lbrace {
        push(p, else_name(p, "a name or '{' after 'else'"))
        if p.k == .comma {
            advance(p)
            push(p, else_name(p, "a name or '{' after 'else'"))
        }
    }
    names := list(p, from)
    blk := block(p)
    return node(p, .or_else, t, s, blk, names)
}

else_name :: fn(p: *Parser, what: string) -> u32 {
    if p.k == .unquote { return unquote(p) }
    t := expect(p, .ident, what)
    return node(p, .ident, t, 0, 0, 0)
}

// The single IDENT on the left of `::`, `:` or a label (E0212/E0213);
// returns its token and pops the left side.
single_left :: fn(p: *Parser, from: int, count: int, what: string) -> u32 {
    first := p.stack.items[from]
    if count > 1 {
        shape(p, 212, first_tok(p, p.stack.items[from + 1]), "only one name may be declared here")
    } else if !is_name(p, first) {
        shape(p, 213, first_tok(p, first), "the left side must be a name")
    }
    p.stack.n = from
    return first_tok(p, first)
}

// Cond = Expr [ ":=" Expr ] .
cond :: fn(p: *Parser) -> u32 {
    e := expr(p, false)
    if p.k != .define || p.failed { return e }
    if !is_name(p, e) {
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
    n1 := name_tok(p, "a loop variable name")
    n2: u32 = 0
    if p.k == .comma {
        advance(p)
        n2 = name_tok(p, "a second loop variable name")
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

// SwitchStmt = "switch" Expr "{" { Unquote [ ";" ] } { CaseClause } "}" .
// The leading unquotes are list splices of cases (syn.unquote.list).
switch_stmt :: fn(p: *Parser) -> u32 {
    t := cur(p)
    if !enter(p) { return 0 }
    advance(p)
    operand := expr(p, false)
    _ = expect(p, .lbrace, "'{' after the switch operand")
    from := mark(p)
    while !p.failed && p.k == .unquote {
        u := unquote(p)
        if u == 0 { break }
        if !is_splice(p, u) {
            fail_at(p, p.t.nodes.items[u].tok + 1, "only list splices $(..e) of cases can come before the cases")
            break
        }
        accept(p, u)
        push(p, u)
        if p.k == .semi { advance(p) }
    }
    tg := Tags.{}
    while !p.failed {
        if p.k == .d_tag {
            // CaseItem = { TagItem ";" } CaseClause (syn.tag.target)
            tag_item(p, &tg)
            if p.k == .semi { advance(p) }
            continue
        }
        if p.k != .kw_case && p.k != .kw_else { break }
        cl := case_clause(p)
        if p.failed { break }
        tagged(p, &tg, cl)
        push(p, cl)
    }
    tags_end(p, &tg)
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

// CaseClause = ( "case" ExprList | "else" ) ":" StmtList .
case_clause :: fn(p: *Parser) -> u32 {
    ct := cur(p)
    values: u32 = 0
    is_else := p.k == .kw_else
    advance(p)
    if !is_else {
        f2 := mark(p)
        if !starts_expr(p.k) {
            expected(p, "a case value")
            return 0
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
    return c
}

// AssertStmt = ( "assert" | "audit" ) "(" Expr [ "," Str { "," Expr } ] [ "," ] ")" .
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
        if p.k == .string_lit || p.k == .unquote {
            msg = str_tok(p, "")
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
