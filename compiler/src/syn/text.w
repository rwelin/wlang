// syn/text.w: the texts of code (spec code.ast.format, code.ast.source).

// ---- canonical text (code.ast.format) ------------------------------------------------------------

Printer :: struct {
    a:       *Allocator
    names:   *intern.Interner
    tt:      *types.Table
    tr:      Tr
    b:       *str.Builder
    glue:    bool       // no space before the next token
    started: bool
    rename:  ?Rename
    mark:    u32        // write_node_as: the node whose text's span is recorded (0: none)
    m_lo:    int
    m_hi:    int
}

// How write_node_as prints names: f gives the text of a name (interned
// id), or "" for its own.
pub Rename :: struct {
    pub ctx: any
    pub f:   fn(ctx: any, name: u32) -> string
}

// A token, after a space unless glued.
sp :: fn(p: *Printer, x: string) {
    if p.started && !p.glue { _ = str.append(p.b, " ") }
    _ = str.append(p.b, x)
    p.started = true
    p.glue = false
}

// A token with no space before it.
tight :: fn(p: *Printer, x: string) {
    p.glue = true
    sp(p, x)
}

// A token with no space after it.
open :: fn(p: *Printer, x: string) {
    sp(p, x)
    p.glue = true
}

// A token with no space before or after it.
join :: fn(p: *Printer, x: string) {
    tight(p, x)
    p.glue = true
}

// Writes the canonical text of code h to b.
pub write_format :: fn(s: *Store, h: u32, b: *str.Builder) {
    if h == 0 { return }
    fh := flat(s, h)    // may grow s.ents: read it after the call
    e := s.ents.items[fh]
    p := Printer.{ a = s.a, names = s.names, tt = s.tt, tr = tree(s, e.tree), b = b }
    if e.list {
        n := ast.list_len(p.tr.t, e.idx)
        sep := "; "
        if n > 0 && kind_category(nd(p.tr, ast.list_at(p.tr.t, e.idx, 0)).kind) == .expr { sep = ", " }
        items(&p, e.idx, sep)
        return
    }
    node(&p, e.idx)
}

// Writes the canonical text of node n of tree tr to b.
pub write_node :: fn(a: *Allocator, names: *intern.Interner, tt: *types.Table, tr: Tr, n: u32, b: *str.Builder) {
    p := Printer.{ a = a, names = names, tt = tt, tr = tr, b = b }
    node(&p, n)
}

// write_node, with names printed by rn (w1 expand: hidden names as NAME@K);
// returns the span of node mark's text in b (-1, -1: not written).
pub write_node_as :: fn(a: *Allocator, names: *intern.Interner, tt: *types.Table, tr: Tr, n: u32, b: *str.Builder, rn: Rename,
                        mark: u32) -> (int, int) {
    p := Printer.{ a = a, names = names, tt = tt, tr = tr, b = b, rename = rn, mark = mark, m_lo = -1, m_hi = -1 }
    node(&p, n)
    return p.m_lo, p.m_hi
}

// The canonical text of code h (owned by the store).
pub format :: fn(s: *Store, h: u32) -> string {
    b := str.builder(s.a)
    write_format(s, h, &b)
    x := str.finish(&b)
    vec.push(&s.strs, s.a, x)
    return x
}

// The tags of an item (list l), each an item `#tag E;` before it.
tags :: fn(p: *Printer, l: u32) {
    for i in 0..ast.list_len(p.tr.t, l) {
        sp(p, "#tag")
        node(p, ast.list_at(p.tr.t, l, i))
        tight(p, ";")
    }
}

// The items of list l, separated by sep ("; " or ", ").
items :: fn(p: *Printer, l: u32, sep: string) {
    for i in 0..ast.list_len(p.tr.t, l) {
        if i > 0 {
            if sep == "; " { tight(p, ";") } else { tight(p, ",") }
        }
        node(p, ast.list_at(p.tr.t, l, i))
    }
}

name :: fn(p: *Printer, t: u32) {
    if t == 0 { return }
    id := tk(p.tr, t).aux
    if rn := p.rename {
        x := rn.f(rn.ctx, id)
        if x != "" {
            sp(p, x)
            return
        }
    }
    sp(p, intern.name(p.names, id))
}

string_tok :: fn(p: *Printer, t: u32) {
    b := str.builder(p.a)
    defer str.builder_release(&b)
    write_quoted(&b, lex.string_value(p.tr.lx, t), '"')
    sp(p, str.finish(&b))
}

// The precedence of binary node n (0: not a binary).
prec_of :: fn(p: *Printer, n: u32) -> int {
    x := nd(p.tr, n)
    if x.kind != .binary { return 0 }
    return parse.prec(x.op)
}

// An operand: in parentheses when wrap.
operand :: fn(p: *Printer, n: u32, wrap: bool) {
    if wrap {
        open(p, "(")
        node(p, n)
        tight(p, ")")
        return
    }
    node(p, n)
}

// The base of a suffix (call, index, select, …): in parentheses when it is
// a prefix or binary expression.
base :: fn(p: *Printer, n: u32) {
    k := nd(p.tr, n).kind
    operand(p, n, k == .binary || k == .unary)
}

pbody :: fn(p: *Printer, n: u32) {
    x := nd(p.tr, n)
    if x.kind != .block || ast.list_len(p.tr.t, x.a) == 0 {
        sp(p, "{}")
        return
    }
    sp(p, "{")
    items(p, x.a, "; ")
    sp(p, "}")
}

// A braced list of parts ({ a; b }, {} when empty).
braced :: fn(p: *Printer, l: u32) {
    if ast.list_len(p.tr.t, l) == 0 {
        sp(p, "{}")
        return
    }
    sp(p, "{")
    items(p, l, "; ")
    sp(p, "}")
}

// "(" items ")" after a glued "(".
args :: fn(p: *Printer, l: u32) {
    join(p, "(")
    items(p, l, ", ")
    tight(p, ")")
}

node :: fn(p: *Printer, n: u32) {
    if n == 0 || n != p.mark {
        node_text(p, n)
        return
    }
    p.m_lo = str.builder_len(p.b)
    if p.started && !p.glue { p.m_lo += 1 }
    node_text(p, n)
    p.m_hi = str.builder_len(p.b)
}

node_text :: fn(p: *Printer, n: u32) {
    if n == 0 { return }
    s := p
    tr := p.tr
    x := nd(tr, n)
    switch x.kind {
    case .ident: name(p, x.tok)
    case .int_lit:
        b := str.builder(s.a)
        defer str.builder_release(&b)
        write_u64(&b, lex.int_value(tr.lx, x.tok))
        sp(p, str.finish(&b))
    case .float_lit:
        d := lex.float_text(tr.lx, tr.src, x.tok)
        out: vec.Vec(u8)
        defer vec.free(&out, s.a)
        for ch in d {
            if ch != '_' { vec.push(&out, s.a, ch) }
        }
        t, _ := str.from_bytes(s.a, vec.view(&out))
        sp(p, t)
        str.free(s.a, t)
    case .char_lit:
        b := str.builder(s.a)
        defer str.builder_release(&b)
        _ = str.append(&b, "'")
        r := tk(tr, x.tok).aux
        if r < 0x80 { write_quoted_byte(&b, truncate(u8, r), '\'') } else { _ = str.append_rune(&b, cast(rune, r)) }
        _ = str.append(&b, "'")
        sp(p, str.finish(&b))
    case .string_lit: string_tok(p, x.tok)
    case .true_lit: sp(p, "true")
    case .false_lit: sp(p, "false")
    case .none_lit: sp(p, "none")
    case .value_ref: sp(p, lex.string_value(tr.lx, x.tok))
    case .type_ref:
        b := str.builder(s.a)
        defer str.builder_release(&b)
        types.write_name(s.tt, x.a, &b)
        sp(p, str.finish(&b))
    case .paren: operand(p, x.a, true)
    case .implicit_sel:
        open(p, ".")
        name(p, x.a)
    case .composite:
        if x.a != 0 { base(p, x.a) }
        join(p, ".{")
        items(p, x.b, ", ")
        tight(p, "}")
    case .field_init:
        name(p, x.tok)
        sp(p, "=")
        node(p, x.a)
    case .dollar:
        open(p, "$")
        name(p, x.a)
    case .unary:
        open(p, lex.spelling(x.op))
        operand(p, x.a, nd(tr, x.a).kind == .binary)
    case .binary:
        pr := parse.prec(x.op)
        l := prec_of(p, x.a)
        operand(p, x.a, l != 0 && l < pr)
        sp(p, lex.spelling(x.op))
        r := prec_of(p, x.b)
        operand(p, x.b, r != 0 && r <= pr)
    case .call:
        base(p, x.a)
        args(p, x.b)
    case .spread:
        open(p, "..")
        node(p, x.a)
    case .index:
        base(p, x.a)
        join(p, "[")
        node(p, x.b)
        tight(p, "]")
    case .slice_expr:
        base(p, x.a)
        join(p, "[")
        node(p, x.b)
        join(p, "..")
        node(p, x.c)
        tight(p, "]")
    case .select:
        base(p, x.a)
        join(p, ".")
        name(p, x.tok)
    case .deref:
        base(p, x.a)
        tight(p, ".*")
    case .fn_expr:
        if x.flags & ast.UNSAFE != 0 { sp(p, "unsafe") }
        sp(p, "fn")
        args(p, x.a)
        nr := ast.list_len(tr.t, x.b)
        if nr > 0 {
            sp(p, "->")
            if x.flags & ast.RESULTS_NAMED != 0 || nr != 1 {
                open(p, "(")
                items(p, x.b, ", ")
                tight(p, ")")
            } else {
                node(p, ast.list_at(tr.t, x.b, 0))
            }
        }
        rec := cast(int, x.c)
        cl := tr.t.extra.items[rec]
        for i in 0..ast.list_len(tr.t, cl) { node(p, ast.list_at(tr.t, cl, i)) }
        bd := tr.t.extra.items[rec + 1]
        if bd != 0 { pbody(p, bd) }
    case .param:
        if x.flags & ast.DOLLAR != 0 { open(p, "$") }
        name(p, x.tok)
        tight(p, ":")
        if x.flags & ast.VARIADIC != 0 { open(p, "..") }
        node(p, x.a)
    case .result:
        name(p, x.tok)
        tight(p, ":")
        node(p, x.a)
    case .contract:
        if x.flags & ast.ENSURES != 0 { sp(p, "ensures") } else { sp(p, "requires") }
        if x.flags & ast.AUDIT != 0 { sp(p, "audit") }
        node(p, x.a)
    case .ptr_type:
        open(p, "*")
        node(p, x.a)
    case .opt_type:
        open(p, "?")
        node(p, x.a)
    case .slice_type:
        open(p, "[")
        join(p, "]")
        node(p, x.a)
    case .array_type:
        open(p, "[")
        node(p, x.a)
        join(p, "]")
        node(p, x.b)
    case .struct_type:
        sp(p, "struct")
        braced(p, x.a)
    case .field:
        tags(p, x.b)
        if x.flags & ast.PUB != 0 { sp(p, "pub") }
        name(p, x.tok)
        tight(p, ":")
        node(p, x.a)
    case .enum_type:
        sp(p, "enum")
        node(p, x.a)
        braced(p, x.b)
    case .member:
        tags(p, x.b)
        name(p, x.tok)
        if x.a != 0 {
            sp(p, "=")
            node(p, x.a)
        }
    case .union_type:
        sp(p, "union")
        braced(p, x.a)
    case .variant:
        tags(p, x.b)
        name(p, x.tok)
        if x.a != 0 {
            tight(p, ":")
            node(p, x.a)
        }
    case .distinct_type:
        sp(p, "distinct")
        node(p, x.a)
    case .import_expr:
        sp(p, "import")
        string_tok(p, x.a)
    case .error_expr:
        sp(p, "error")
        string_tok(p, x.a)
    case .run:
        sp(p, "#run")
        node(p, x.a)
    case .system: sp(p, "#system")
    case .foreign, .export_expr:
        if x.kind == .foreign { sp(p, "#foreign") } else { sp(p, "#export") }
        string_tok(p, x.a)
        node(p, x.b)
    case .insert:
        sp(p, "#insert")
        node(p, x.a)
    case .macro_call:
        open(p, "@")
        path(p, x.a)
        args(p, x.b)
        if x.c != 0 { pbody(p, x.c) }
    case .block: pbody(p, n)
    case .if_stmt, .while_stmt:
        if x.kind == .if_stmt { sp(p, "if") } else { sp(p, "while") }
        cond(p, x.a)
        pbody(p, x.b)
        if x.c != 0 {
            sp(p, "else")
            if nd(tr, x.c).kind == .if_stmt { node(p, x.c) } else { pbody(p, x.c) }
        }
    case .for_stmt:
        sp(p, "for")
        hd := nd(tr, x.a)
        if hd.flags & ast.REF != 0 { open(p, "&") }
        name(p, hd.tok)
        if hd.a != 0 {
            tight(p, ",")
            name(p, hd.a)
        }
        sp(p, "in")
        node(p, hd.b)
        if hd.c != 0 {
            join(p, "..")
            node(p, hd.c)
        }
        pbody(p, x.b)
    case .switch_stmt:
        sp(p, "switch")
        node(p, x.a)
        braced(p, x.b)
    case .case_clause:
        tags(p, x.c)
        if x.flags & ast.ELSE != 0 {
            sp(p, "else")
        } else {
            sp(p, "case")
            items(p, x.a, ", ")
        }
        tight(p, ":")
        items(p, x.b, "; ")
    case .return_stmt:
        sp(p, "return")
        items(p, x.a, ", ")
    case .break_stmt, .continue_stmt:
        if x.kind == .break_stmt { sp(p, "break") } else { sp(p, "continue") }
        name(p, x.a)
    case .labeled:
        name(p, x.tok)
        tight(p, ":")
        node(p, x.a)
    case .defer_stmt:
        sp(p, "defer")
        node(p, x.a)
    case .unsafe_block:
        sp(p, "unsafe")
        pbody(p, x.a)
    case .unchecked:
        sp(p, "#unchecked")
        pbody(p, x.a)
    case .assert_stmt:
        if x.flags & ast.AUDIT != 0 { sp(p, "audit") } else { sp(p, "assert") }
        join(p, "(")
        node(p, x.a)
        if x.b != 0 {
            tight(p, ",")
            string_tok(p, x.b)
            for i in 0..ast.list_len(tr.t, x.c) {
                tight(p, ",")
                node(p, ast.list_at(tr.t, x.c, i))
            }
        }
        tight(p, ")")
    case .expr_stmt: node(p, x.a)
    case .define, .assign:
        items(p, x.a, ", ")
        if x.kind == .define { sp(p, ":=") } else { sp(p, "=") }
        items(p, x.b, ", ")
    case .op_assign:
        node(p, x.a)
        sp(p, lex.spelling(x.op))
        node(p, x.b)
    case .or_else:
        node(p, x.a)
        sp(p, "else")
        if x.flags & ast.RETURN != 0 {
            sp(p, "return")
            if ast.list_len(p.tr.t, x.c) > 0 {
                open(p, ".")
                node(p, ast.list_at(p.tr.t, x.c, 0))
            }
            return
        }
        if x.c != 0 { items(p, x.c, ", ") }
        pbody(p, x.b)
    case .var_decl:
        name(p, x.tok)
        tight(p, ":")
        node(p, x.a)
        if x.b != 0 {
            sp(p, "=")
            node(p, x.b)
        }
    case .const_decl:
        tags(p, x.c)
        if x.flags & ast.PUB != 0 { sp(p, "pub") }
        name(p, x.tok)
        if x.a != 0 {
            sp(p, ":")
            node(p, x.a)
            sp(p, ":")
        } else {
            sp(p, "::")
        }
        node(p, x.b)
    case .test_decl:
        sp(p, "test")
        string_tok(p, x.tok)
        if x.flags & ast.PARENS != 0 {
            open(p, "(")
            node(p, x.a)
            tight(p, ")")
        }
        pbody(p, x.b)
    else:
        sp(p, "?")
    }
}

cond :: fn(p: *Printer, n: u32) {
    x := nd(p.tr, n)
    if x.kind == .cond_bind {
        name(p, x.tok)
        sp(p, ":=")
        node(p, x.a)
        return
    }
    node(p, n)
}

// The path of an invocation: a.b.c.
path :: fn(p: *Printer, n: u32) {
    x := nd(p.tr, n)
    if x.kind == .select {
        path(p, x.a)
        join(p, ".")
        name(p, x.tok)
        return
    }
    name(p, x.tok)
}

// Writes x in decimal.
pub write_u64 :: fn(b: *str.Builder, x: u64) {
    if x < 0x8000_0000_0000_0000 {
        _ = str.append_int(b, bitcast(i64, x))
        return
    }
    d: [20]u8
    k := 20
    y := x
    while y > 0 {
        k -= 1
        d[k] = truncate(u8, y % 10) + '0'
        y /= 10
    }
    for i in k..20 { _ = str.append_rune(b, cast(rune, d[i])) }
}

// Writes the bytes of a quoted string (between quotes q, as in
// type.name.ct_value): ASCII by write_quoted_byte, other sequences verbatim.
pub write_quoted :: fn(b: *str.Builder, s: string, q: u8) {
    _ = str.append_rune(b, cast(rune, q))
    i := 0
    while i < len(s) {
        if s[i] < 0x80 {
            write_quoted_byte(b, s[i], q)
            i += 1
        } else {
            j := i + 1
            while j < len(s) && s[j] >= 0x80 { j += 1 }
            _ = str.append(b, s[i..j])
            i = j
        }
    }
    _ = str.append_rune(b, cast(rune, q))
}

// One ASCII byte of a quoted string or rune literal (type.name.ct_value):
// \\, the quote q, LF, CR and tab escaped, other control bytes as \\xHH.
pub write_quoted_byte :: fn(b: *str.Builder, ch: u8, q: u8) {
    if ch == q || ch == '\\' {
        _ = str.append(b, "\\")
        _ = str.append_rune(b, cast(rune, ch))
    } else if ch == '\n' {
        _ = str.append(b, "\\n")
    } else if ch == '\r' {
        _ = str.append(b, "\\r")
    } else if ch == '\t' {
        _ = str.append(b, "\\t")
    } else if ch < 0x20 || ch == 0x7f {
        hex :: "0123456789abcdef"
        _ = str.append(b, "\\x")
        _ = str.append(b, hex[cast(int, ch >> 4)..cast(int, ch >> 4) + 1])
        _ = str.append(b, hex[cast(int, ch & 15)..cast(int, ch & 15) + 1])
    } else {
        _ = str.append_rune(b, cast(rune, ch))
    }
}

// ---- program text (code.ast.source) --------------------------------------------------------------

// The byte range of node n of file tree tr: from its first token to the
// end of its last token.
pub span :: fn(tr: Tr, n: u32) -> (int, int) {
    ft := ast.first_token(tr.t, n)
    lt := last_token(tr, n)
    return cast(int, tk(tr, ft).pos), lex.token_end(tr.src, tk(tr, lt))
}

// The last token of node n of file tree tr: its greatest token, followed
// by the closing brackets it leaves open (a call's `)`, a struct's `}`).
pub last_token :: fn(tr: Tr, n: u32) -> u32 {
    ft := ast.first_token(tr.t, n)
    m := max_tok(tr, n, ft)
    depth := 0
    for i in ft..m + 1 {
        switch tk(tr, i).kind {
        case .lparen, .lbrack, .lbrace, .dotbrace: depth += 1
        case .rparen, .rbrack, .rbrace: depth -= 1
        else:
        }
    }
    k := m
    while depth > 0 && cast(int, k) + 1 < tr.lx.toks.n {
        k += 1
        switch tk(tr, k).kind {
        case .lparen, .lbrack, .lbrace, .dotbrace: depth += 1
        case .rparen, .rbrack, .rbrace: depth -= 1
        else:
        }
    }
    return k
}

max_tok :: fn(tr: Tr, n: u32, m: u32) -> u32 {
    if n == 0 { return m }
    x := nd(tr, n)
    sh := ast.SHAPES[cast(int, x.kind)]
    r := m
    if x.tok > r { r = x.tok }
    vals := [3]u32.{ x.a, x.b, x.c }
    for i in 0..3 {
        v := vals[i]
        switch sh[i + 1] {
        case 'n': r = max_tok(tr, v, r)
        case 'p', 'i', 's':
            if v > r { r = v }
        case 'l': r = max_list(tr, v, r)
        case 'q':
            if x.flags & ast.LIST != 0 { r = max_list(tr, v, r) } else { r = max_tok(tr, v, r) }
        case 'f':
            r = max_list(tr, tr.t.extra.items[cast(int, v)], r)
            r = max_tok(tr, tr.t.extra.items[cast(int, v) + 1], r)
        case 'r':
            r = max_tok(tr, tr.t.extra.items[cast(int, v)], r)
            r = max_tok(tr, tr.t.extra.items[cast(int, v) + 1], r)
            r = max_list(tr, tr.t.extra.items[cast(int, v) + 2], r)
        else:
        }
    }
    return r
}

max_list :: fn(tr: Tr, l: u32, m: u32) -> u32 {
    r := m
    for i in 0..ast.list_len(tr.t, l) { r = max_tok(tr, ast.list_at(tr.t, l, i), r) }
    return r
}

// ast.source(h): the program text of a view, or none.
pub source :: fn(s: *Store, h: u32) -> ?string {
    if h == 0 { return none }
    fh := flat(s, h)    // may grow s.ents: read it after the call
    e := s.ents.items[fh]
    if e.tree < 0 { return none }
    tr := tree(s, e.tree)
    n := e.idx
    if e.list {
        k := ast.list_len(tr.t, n)
        if k == 0 { return none }
        lo, _ := span(tr, ast.list_at(tr.t, n, 0))
        _, hi := span(tr, ast.list_at(tr.t, n, k - 1))
        return keep(s, tr.src[lo..hi])
    }
    // a node of program text whose tokens are synthetic has no source
    if tk(tr, ast.first_token(tr.t, n)).flags & lex.SYNTH != 0 { return none }
    lo, hi := span(tr, n)
    return keep(s, tr.src[lo..hi])
}
