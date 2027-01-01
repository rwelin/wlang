// syn/copy.w: copying trees.  One walk over ast.SHAPES copies a subtree
// from one tree to another, in post-order (a subtree's nodes are
// contiguous, as fn_expr's record requires), in one of four modes:
//
//   CM_VIEW    a file's nodes into the store: each token remembers the file
//              token it came from
//   CM_PARSED  a parsed text into the store: identifiers with use-site context
//   CM_QUOTE   a quote's template into the store: identifiers get the quote
//              context of the template's module, unquotes are replaced by
//              their values (code.quote.convert)
//   CM_SPLICE  the store, or a view of the same file, into a file: the
//              tokens of program text are reused, the others are new
//              synthetic tokens at the invocation's position (or at an
//              ast.with_pos position), with hygienic names (macro.hyg.mark)

CM_VIEW   : u8 : 1
CM_PARSED : u8 : 2
CM_QUOTE  : u8 : 3
CM_SPLICE : u8 : 4
CM_REPOS  : u8 : 5     // ast.with_pos: into the store, every token without its origin

// The context of a store token copied from program text by ast.with_pos:
// its name is final (spliced unchanged: macro.hyg.mark, identifiers that
// already have a mark keep it; program text is not use-site code of a
// nested expansion).
CTX_FINAL : u32 : 0xFFFF_FFFF

// The kinds of unquote values.
pub U_CODE   : u8 : 1
pub U_STRING : u8 : 2
pub U_TYPE   : u8 : 3
pub U_VALUE  : u8 : 4
pub U_ITEMS  : u8 : 5     // the codes of a []code (list splices)

// The value of an unquote's operand, converted by its type.
pub UVal :: struct {
    pub kind:  u8
    pub h:     u32          // code; type; value id
    pub ty:    u32          // a value's type
    pub s:     string       // string; a value's canonical text
    pub items: []u32        // U_ITEMS
}

// The positions of unquotes (code.quote.convert).
pub UP_OPERAND : u8 : 1
pub UP_NAME    : u8 : 2
pub UP_STR     : u8 : 3
pub UP_SPLICE  : u8 : 4

Copier :: struct {
    s:     *Store
    src:   Tr
    dst:   Tr
    mode:  u8
    ctx:   u32          // CM_QUOTE: the context of the template's identifiers
    uq:    []u32        // CM_QUOTE: the unquotes (node, position) in source order
    uv:    []UVal
    err:   string       // CM_QUOTE: a requires violation ("": none)
    pos:   u32          // CM_SPLICE: the position of new tokens
    mark:  u32
    use_ctx: u32        // the context of use-site identifiers (0: plain names)
    qm:    int          // cache: module qm's quote context with this mark is qc
    qc:    u32
    nodes: int
    blank: u32
    plain: bool         // CM_SPLICE: the token being copied names a member (no alias)
}

add :: fn(cp: *Copier, n: ast.Node) -> u32 {
    cp.nodes += 1
    if cp.dst.file == -1 { return snode(cp.s, n) }
    return ast.add(cp.dst.t, cp.s.a, n)
}

// A copy of token t of tr, with its literal value stored in lx.
content :: fn(s: *Store, tr: Tr, t: u32, lx: *lex.Lexed) -> lex.Token {
    x := tk(tr, t)
    o := lex.Token.{ kind = x.kind, flags = x.flags & (lex.AUTO | lex.RAW), aux = x.aux }
    switch x.kind {
    case .int_lit: o.aux = lex.add_int(lx, s.a, lex.int_value(tr.lx, t))
    case .float_lit:
        o.aux = lex.add_float(lx, s.a, lex.float_text(tr.lx, tr.src, t))
        o.flags |= lex.XSTR
    case .string_lit:
        o.aux = lex.add_string(lx, s.a, lex.string_value(tr.lx, t))
        o.flags |= lex.XSTR
    else:
    }
    return o
}

// The store copy of token t of file tree tr (remembering its origin).
token_from :: fn(s: *Store, tr: Tr, t: u32) -> u32 {
    return stok(s, content(s, tr, t, &s.lx), TokInfo.{ file = tr.file, tok = t, org = origin(s, tr.file, t) })
}

// Where token t of the copier's source was written.
src_org :: fn(cp: *Copier, t: u32) -> Org {
    if cp.src.file >= 0 { return origin(cp.s, cp.src.file, t) }
    return cp.s.tinfo.items[t].org
}

copier :: fn(s: *Store, src: Tr, dst: Tr, mode: u8) -> Copier {
    return Copier.{ s = s, src = src, dst = dst, mode = mode, qm = -1, blank = intern.intern_string(s.names, "_") }
}

// The store copy of node n of file tree tr.
copy_view :: fn(s: *Store, tr: Tr, n: u32) -> u32 {
    cp := copier(s, tr, tree(s, -1), CM_VIEW)
    return cp_node(&cp, n)
}

// The store copy of node n of a parsed text.
copy_parsed :: fn(s: *Store, tr: Tr, n: u32) -> u32 {
    cp := copier(s, tr, tree(s, -1), CM_PARSED)
    return cp_node(&cp, n)
}

cp_node :: fn(cp: *Copier, n: u32) -> u32 {
    if n == 0 { return 0 }
    x := nd(cp.src, n)
    if cp.mode == CM_QUOTE && x.kind == .unquote { return uq_node(cp, n) }
    saved := cp.pos
    if cp.mode == CM_SPLICE && cp.src.file == -1 {
        p := cp.s.npos.items[n]
        if p.file >= 0 && p.file == cp.dst.file { cp.pos = cp.dst.lx.toks.items[p.tok].pos }
    }
    sh := ast.SHAPES[cast(int, x.kind)]
    first := cast(u32, cp.dst.t.nodes.n)
    o := x
    // the names of fields, members and variants are not hygienic: they
    // are looked up in their types
    saved_plain := cp.plain
    cp.plain = member_name(x.kind)
    o.tok = cp_tok(cp, x.tok, sh[0])
    o.a = cp_field(cp, x, x.a, sh[1], first)
    cp.plain = false
    o.b = cp_field(cp, x, x.b, sh[2], first)
    o.c = cp_field(cp, x, x.c, sh[3], first)
    cp.plain = saved_plain
    cp.pos = saved
    return add(cp, o)
}

// Do the name tokens of nodes of kind k name members of a type?
member_name :: fn(k: Kind) -> bool {
    switch k {
    case .select, .field_init, .implicit_sel, .field, .member, .variant: return true
    else: return false
    }
}

cp_field :: fn(cp: *Copier, x: ast.Node, v: u32, role: u8, first: u32) -> u32 {
    switch role {
    case 'n':
        cp.plain = false
        return cp_node(cp, v)
    case 'l':
        cp.plain = false
        return cp_list(cp, v)
    case 'p', 'i', 's': return cp_tok(cp, v, role)
    case 'v': return v
    case 'q':
        if x.flags & ast.LIST != 0 { return cp_list(cp, v) }
        return cp_node(cp, v)
    case 'f':
        rec := cast(int, v)
        cl := cp_list(cp, cp.src.t.extra.items[rec])
        bd := cp_node(cp, cp.src.t.extra.items[rec + 1])
        return ast.make_record(cp.dst.t, cp.s.a, cl, bd, first)
    case 'r':
        rec := cast(int, v)
        bd := cp_node(cp, cp.src.t.extra.items[rec])
        wk := cp_node(cp, cp.src.t.extra.items[rec + 1])
        rl := cp_list(cp, cp.src.t.extra.items[rec + 2])
        return ast.make_record(cp.dst.t, cp.s.a, bd, wk, rl)
    else:
        return 0
    }
}

cp_list :: fn(cp: *Copier, l: u32) -> u32 {
    s := cp.s
    from := s.stack.n
    for i in 0..ast.list_len(cp.src.t, l) {
        item := ast.list_at(cp.src.t, l, i)
        if cp.mode == CM_QUOTE {
            xi := nd(cp.src, item)
            if xi.kind == .unquote {
                if xi.flags & ast.SPLICE != 0 { uq_items(cp, item) } else { vec.push(&s.stack, s.a, uq_node(cp, item)) }
                continue
            }
            if xi.kind == .expr_stmt && nd(cp.src, xi.a).kind == .unquote {
                uq_stmt(cp, xi.a)
                continue
            }
        }
        vec.push(&s.stack, s.a, cp_node(cp, item))
    }
    // absent items (an absent unquote value) are dropped
    j := from
    for i in from..s.stack.n {
        if s.stack.items[i] != 0 {
            s.stack.items[j] = s.stack.items[i]
            j += 1
        }
    }
    s.stack.n = j
    return ast.make_list(cp.dst.t, s.a, &s.stack, from)
}

cp_tok :: fn(cp: *Copier, t: u32, role: u8) -> u32 {
    if t == 0 { return 0 }
    s := cp.s
    k := tk(cp.src, t).kind
    switch cp.mode {
    case CM_VIEW:
        return token_from(s, cp.src, t)
    case CM_PARSED:
        return stok(s, content(s, cp.src, t, &s.lx), TokInfo.{ file = -1 })
    case CM_REPOS:
        // a token of program text keeps its name as it is (CTX_FINAL)
        ctx := CTX_FINAL
        if cp.src.file < 0 && s.tinfo.items[t].file < 0 { ctx = s.tinfo.items[t].ctx }
        return stok(s, content(s, cp.src, t, &s.lx), TokInfo.{ file = -1, ctx = ctx, org = src_org(cp, t) })
    case CM_QUOTE:
        // (a 'p' token that is an unquote's `$(` only locates its node, as
        // the first token of an expression statement does)
        if k == .unquote && role != 'p' { return uq_tok(cp, t, role) }
        // identifiers and literals' `.{` carry the quote's context
        // (macro.hyg.access)
        ctx: u32 = 0
        if k == .ident || k == .dotbrace { ctx = cp.ctx }
        org := origin(s, cp.src.file, t)
        if org.file1 - 1 == cp.src.file && org.tok == t { org.quote = true }    // written in the quote
        return stok(s, content(s, cp.src, t, &s.lx), TokInfo.{ file = -1, ctx = ctx, org = org })
    else:
    }
    // CM_SPLICE
    if cp.src.file >= 0 {
        if cp.src.file == cp.dst.file { return t }
        return synth(cp, content(s, cp.src, t, cp.dst.lx), origin(s, cp.src.file, t))
    }
    info := s.tinfo.items[t]
    if info.file >= 0 {
        if info.file == cp.dst.file { return info.tok }
        return synth(cp, content(s, tree(s, info.file), info.tok, cp.dst.lx), info.org)
    }
    o := content(s, cp.src, t, cp.dst.lx)
    if info.ctx == CTX_FINAL { return synth(cp, o, info.org) }
    if o.kind == .dotbrace && info.ctx != 0 && !s.ctxs.items[info.ctx].fresh {
        // the module the literal was written in, + 1 (literal_module)
        o.aux = cast(u32, s.ctxs.items[info.ctx].m + 1)
    }
    if o.kind == .ident && o.aux != cp.blank && !cp.plain {
        if info.ctx == 0 {
            if cp.use_ctx != 0 { o.aux = alias(s, o.aux, cp.use_ctx) }
        } else {
            x := s.ctxs.items[info.ctx]
            if x.fresh {
                o.aux = alias(s, o.aux, info.ctx)
            } else {
                if x.m != cp.qm {
                    cp.qm = x.m
                    cp.qc = quote_ctx(s, x.m, cp.mark)
                }
                o.aux = alias(s, o.aux, cp.qc)
            }
        }
    }
    return synth(cp, o, info.org)
}

// A new synthetic token of the destination file, written at org.
synth :: fn(cp: *Copier, o: lex.Token, org: Org) -> u32 {
    x := o
    x.flags |= lex.SYNTH
    x.pos = cp.pos
    t := lex.add_token(cp.dst.lx, cp.s.a, x)
    add_origin(cp.s, cp.dst.file, t, org)
    return t
}

// ---- quotes (code.quote.eval) ----------------------------------------------------------------

// The index of unquote u in cp.uq.
uq_index :: fn(cp: *Copier, u: u32) -> int {
    i := 0
    while i < len(cp.uq) {
        if cp.uq[i] == u { return i / 2 }
        i += 2
    }
    return -1
}

fail :: fn(cp: *Copier, msg: string) {
    if cp.err == "" { cp.err = msg }
}

// An unquote in an Operand position.
uq_node :: fn(cp: *Copier, u: u32) -> u32 {
    i := uq_index(cp, u)
    if i < 0 { return 0 }
    v := cp.uv[i]
    s := cp.s
    if cast(u8, cp.uq[2 * i + 1]) == UP_NAME {
        // a Name that the parser read as an expression (the left side of :=)
        if v.kind == U_CODE && kind_of(s, v.h) != .ident {
            fail(cp, "the code in a name position is not an identifier")
            return 0
        }
        if v.kind == U_STRING {
            if !is_name(v.s) && v.s != "_" {
                fail(cp, "the string in a name position is not a name")
                return 0
            }
            return own(s, ident(s, v.s, 0))
        }
    }
    switch v.kind {
    case U_CODE:
        if v.h == 0 { return 0 }
        if s.ents.items[v.h].list {
            fail(cp, "a list is spliced where a single node is expected (a list splice is $(..e))")
            return 0
        }
        return own(s, v.h)
    case U_STRING: return snode(s, ast.Node.{ kind = .string_lit, tok = str_tok(s, v.s) })
    case U_TYPE: return snode(s, ast.Node.{ kind = .type_ref, tok = new_tok(s, .ident, 0, 0), a = v.h })
    case U_VALUE: return snode(s, ast.Node.{ kind = .value_ref, tok = str_tok(s, v.s), a = v.h, b = v.ty })
    else:
        fail(cp, "a list splice $(..e) is permitted only as an item of a list")
        return 0
    }
}

// A list splice: pushes the items.
uq_items :: fn(cp: *Copier, u: u32) {
    i := uq_index(cp, u)
    if i < 0 { return }
    v := cp.uv[i]
    s := cp.s
    if v.kind == U_ITEMS {
        for h in v.items { push_own(cp, h) }
        return
    }
    if v.kind == U_CODE && v.h != 0 && s.ents.items[v.h].list {
        for j in 0..count(s, v.h) { push_own(cp, at(s, v.h, j)) }
        return
    }
    if v.kind == U_CODE && v.h == 0 { return }
    fail(cp, "the operand of a list splice $(..e) is not a list")
}

push_own :: fn(cp: *Copier, h: u32) {
    if h == 0 { return }
    if cp.s.ents.items[h].list {
        fail(cp, "a list item of a list splice is a list")
        return
    }
    x := own(cp.s, h)
    vec.push(&cp.s.stack, cp.s.a, x)
}

// An unquote that is a whole statement: its code's items, a statement,
// or an expression statement.
uq_stmt :: fn(cp: *Copier, u: u32) {
    i := uq_index(cp, u)
    if i < 0 { return }
    v := cp.uv[i]
    s := cp.s
    if v.kind == U_CODE {
        if v.h == 0 { return }
        if s.ents.items[v.h].list {
            for j in 0..count(s, v.h) { push_own(cp, at(s, v.h, j)) }
            return
        }
        if category(s, v.h) != .expr {
            push_own(cp, v.h)
            return
        }
    }
    e := uq_node(cp, u)
    if e == 0 { return }
    vec.push(&s.stack, s.a, snode(s, ast.Node.{ kind = .expr_stmt, tok = ast.first_token(&s.tree, e), a = e }))
}

// An unquote in a name (Name) or string (Str) position: the token.
uq_tok :: fn(cp: *Copier, t: u32, role: u8) -> u32 {
    i := uq_index(cp, ast.unquote_at(cp.src.t, t))
    if i < 0 { return 0 }
    v := cp.uv[i]
    s := cp.s
    if role == 'i' {
        if v.kind == U_CODE {
            if kind_of(s, v.h) != .ident {
                fail(cp, "the code in a name position is not an identifier")
                return 0
            }
            return snode_of(s, own(s, v.h)).tok
        }
        if v.kind == U_STRING {
            if !is_name(v.s) && v.s != "_" {
                fail(cp, "the string in a name position is not a name")
                return 0
            }
            return snode_of(s, own(s, ident(s, v.s, 0))).tok
        }
    } else if role == 's' {
        if v.kind == U_CODE {
            if kind_of(s, v.h) != .string_lit {
                fail(cp, "the code in a string position is not a string literal")
                return 0
            }
            return snode_of(s, own(s, v.h)).tok
        }
        if v.kind == U_STRING { return str_tok(s, v.s) }
    }
    fail(cp, "an unquote of this type is not permitted here")
    return 0
}

// The unquotes of quote q of tree tr, in source order: pushes (node,
// position) pairs onto out.
pub unquotes :: fn(tr: Tr, q: u32, a: *Allocator, out: *vec.Vec(u32)) {
    from := out.n
    qn := nd(tr, q)
    if qn.flags & ast.LIST != 0 { walk_list(tr, qn.a, a, out) } else { walk_node(tr, qn.a, a, out, UP_OPERAND) }
    // sort by token
    us := vec.make(Unquote, a, (out.n - from) / 2)
    defer vec.free_slice(a, us)
    for k in 0..len(us) {
        n := out.items[from + 2 * k]
        us[k] = Unquote.{ tok = nd(tr, n).tok, n = n, pos = out.items[from + 2 * k + 1] }
    }
    sort.sort_stable(us, fn(x: Unquote, y: Unquote) -> bool { return x.tok < y.tok })
    for k in 0..len(us) {
        out.items[from + 2 * k] = us[k].n
        out.items[from + 2 * k + 1] = us[k].pos
    }
}

Unquote :: struct {
    tok: u32
    n:   u32
    pos: u32
}

walk_node :: fn(tr: Tr, n: u32, a: *Allocator, out: *vec.Vec(u32), pos: u8) {
    if n == 0 { return }
    x := nd(tr, n)
    if x.kind == .unquote {
        p := pos
        if x.flags & ast.SPLICE != 0 { p = UP_SPLICE }
        vec.push(out, a, n)
        vec.push(out, a, cast(u32, p))
        return
    }
    sh := ast.SHAPES[cast(int, x.kind)]
    walk_field(tr, x, x.tok, sh[0], a, out)
    if x.kind == .define {
        // the left side is names (syn.simple.shape): unquotes there are Names
        walk_names(tr, x.a, a, out)
    } else {
        walk_field(tr, x, x.a, sh[1], a, out)
    }
    walk_field(tr, x, x.b, sh[2], a, out)
    if x.kind == .or_else { walk_names(tr, x.c, a, out) } else { walk_field(tr, x, x.c, sh[3], a, out) }
}

// A list of names that the parser read as expressions.
walk_names :: fn(tr: Tr, l: u32, a: *Allocator, out: *vec.Vec(u32)) {
    for i in 0..ast.list_len(tr.t, l) {
        e := ast.list_at(tr.t, l, i)
        if nd(tr, e).kind == .unquote && nd(tr, e).flags & ast.SPLICE == 0 {
            vec.push(out, a, e)
            vec.push(out, a, cast(u32, UP_NAME))
        } else {
            walk_node(tr, e, a, out, UP_OPERAND)
        }
    }
}

walk_field :: fn(tr: Tr, x: ast.Node, v: u32, role: u8, a: *Allocator, out: *vec.Vec(u32)) {
    switch role {
    case 'n': walk_node(tr, v, a, out, UP_OPERAND)
    case 'l': walk_list(tr, v, a, out)
    case 'q':
        if x.flags & ast.LIST != 0 { walk_list(tr, v, a, out) } else { walk_node(tr, v, a, out, UP_OPERAND) }
    case 'i', 's':
        if v != 0 && tk(tr, v).kind == .unquote {
            u := ast.unquote_at(tr.t, v)
            vec.push(out, a, u)
            if role == 'i' { vec.push(out, a, cast(u32, UP_NAME)) } else { vec.push(out, a, cast(u32, UP_STR)) }
        }
    case 'f':
        rec := cast(int, v)
        walk_list(tr, tr.t.extra.items[rec], a, out)
        walk_node(tr, tr.t.extra.items[rec + 1], a, out, UP_OPERAND)
    else:
    }
}

walk_list :: fn(tr: Tr, l: u32, a: *Allocator, out: *vec.Vec(u32)) {
    for i in 0..ast.list_len(tr.t, l) { walk_node(tr, ast.list_at(tr.t, l, i), a, out, UP_OPERAND) }
}

// Evaluates quote q of file f with the values uv of its unquotes uq (as
// given by `unquotes`): the code, or a requires violation.
pub quote :: fn(s: *Store, f: int, q: u32, uq: []u32, uv: []UVal) -> (u32, string) {
    start(s)
    tr := tree(s, f)
    cp := copier(s, tr, tree(s, -1), CM_QUOTE)
    cp.ctx = quote_ctx(s, s.prog.files.items[f].module, 0)
    cp.uq = uq
    cp.uv = uv
    qn := nd(tr, q)
    h: u32 = 0
    if qn.flags & ast.LIST != 0 {
        h = new_ent(s, Ent.{ tree = -1, list = true, idx = cp_list(&cp, qn.a) })
    } else {
        r := cp_node(&cp, qn.a)
        if r != 0 { h = new_ent(s, Ent.{ tree = -1, idx = r }) }
    }
    if cp.err != "" { return 0, cp.err }
    if !valid_tree(s, h) { return 0, "the quote's result is not a valid tree (a code of the wrong category in a position)" }
    return h, ""
}

// Is every node of h valid (code.ast.valid)?
pub valid_tree :: fn(s: *Store, h: u32) -> bool {
    if h == 0 { return true }
    if s.ents.items[h].list {
        for i in 0..count(s, h) {
            if !valid_tree(s, at(s, h, i)) { return false }
        }
        return true
    }
    if s.ents.items[h].tree >= 0 { return true }        // program text
    f := decode(s, h)
    if f.v == .absent { return true }
    if !valid(s, f) { return false }
    r := roles(f.v)
    for i in 0..len(r) {
        switch r[i] {
        case 's', 'f', 'k', 'u', 'r', 't', 'c', 'v':
        else:
            if !valid_tree(s, cast(u32, f.x[i])) { return false }
        }
    }
    return true
}

// ast.with_pos(h, like): h with like's position: a copy whose tokens have
// no origin (macro.loc.rule: they are all located at like); for a list,
// the list of its items with like's position.
pub with_pos :: fn(s: *Store, h: u32, like: u32) -> u32 {
    if h == 0 { return 0 }
    p := first_pos(s, like)
    e := s.ents.items[h]
    if e.list {
        // each item with like's position
        xs := vec.make(u32, s.a, count(s, h) + 1)
        defer vec.free_slice(s.a, xs)
        for i in 0..count(s, h) { xs[i] = with_pos(s, at(s, h, i), like) }
        return list(s, xs[..count(s, h)])
    }
    start(s)
    cp := copier(s, tree(s, e.tree), tree(s, -1), CM_REPOS)
    c := cp_node(&cp, e.idx)
    s.npos.items[c] = p
    return new_ent(s, Ent.{ tree = -1, idx = c })
}

// The position of h's first token.
first_pos :: fn(s: *Store, h: u32) -> Pos {
    if h == 0 { return Pos.{ file = -1 } }
    e := s.ents.items[h]
    if e.tree == HL {
        if count(s, h) == 0 { return Pos.{ file = -1 } }
        return first_pos(s, at(s, h, 0))
    }
    tr := tree(s, e.tree)
    n := e.idx
    if e.list {
        if ast.list_len(tr.t, n) == 0 { return Pos.{ file = -1 } }
        n = ast.list_at(tr.t, n, 0)
    }
    if e.tree >= 0 { return Pos.{ file = e.tree, tok = ast.first_token(tr.t, n) } }
    if s.npos.items[n].file >= 0 { return s.npos.items[n] }
    t := ast.first_token(tr.t, n)
    info := s.tinfo.items[t]
    return Pos.{ file = info.file, tok = info.tok }
}

// ---- splicing (macro.splice.check) -------------------------------------------------------------

// The result of a splice: the new node (or list) of the file and the
// number of nodes made.
pub Spliced :: struct {
    pub root:  u32
    pub list:  bool
    pub nodes: int
}

// Splices code h into file f, as the expansion of an invocation whose
// first token is `at` and whose callee name is token `callee` (0: an
// #insert): the code is copied into f, its quote-context identifiers get
// a new mark.
pub splice :: fn(s: *Store, h: u32, f: int, at: u32, callee: u32) -> Spliced {
    start(s)
    out := Spliced.{}
    if h == 0 { return out }
    dst := tree(s, f)
    fh := flat(s, h)    // may grow s.ents: read it after the call
    e := s.ents.items[fh]
    // the file's arrays do not move while the result is copied, and the
    // arrays they had stay valid: the checker may iterate over a view of
    // one of the file's lists while it splices (lists never change)
    k := size(s, h, 1 << 40)
    keep_reserve(&dst.t.nodes, s.a, dst.t.nodes.n + k + 1, &s.old_nodes)
    keep_reserve(&dst.t.extra, s.a, dst.t.extra.n + 6 * k + 8, &s.old_extra)
    keep_reserve(&dst.lx.toks, s.a, dst.lx.toks.n + 4 * k + 2, &s.old_toks)
    cp := copier(s, tree(s, e.tree), dst, CM_SPLICE)
    s.marks += 1
    cp.mark = s.marks
    cp.pos = tk(dst, at).pos
    if callee != 0 {
        id := tk(dst, callee).aux
        if intern.is_alias(s.names, id) { cp.use_ctx = intern.tag(s.names, id) }
    }
    // a placeholder before the new tokens (so that `tok - 1` of a new
    // token is a new token too)
    _ = lex.add_token(dst.lx, s.a, lex.Token.{ kind = .semi, flags = lex.SYNTH | lex.AUTO, pos = cp.pos })
    if e.list {
        out.root = cp_list(&cp, e.idx)
        out.list = true
    } else {
        out.root = cp_node(&cp, e.idx)
    }
    out.nodes = cp.nodes
    return out
}

// A new list of file f of the items (the file's old lists, and views of
// them, stay valid).
pub file_list :: fn(s: *Store, f: int, items: []u32) -> u32 {
    start(s)
    dst := tree(s, f)
    keep_reserve(&dst.t.extra, s.a, dst.t.extra.n + len(items) + 1, &s.old_extra)
    from := s.stack.n
    for x in items { vec.push(&s.stack, s.a, x) }
    return ast.make_list(dst.t, s.a, &s.stack, from)
}

// Reserves room for need items in v; an array it replaces is kept (in
// grave) until the store is released, so that views of it stay valid.
keep_reserve :: fn(v: *vec.Vec($T), a: *Allocator, need: int, grave: *vec.Vec([]T)) {
    if need <= len(v.items) { return }
    cap := 2 * len(v.items)
    if cap < need { cap = need }
    nb := vec.make(T, a, cap)
    for i in 0..v.n { nb[i] = v.items[i] }
    vec.push(grave, a, v.items)
    v.items = nb
}

// The number of nodes of code h (limit.macro.nodes), at most limit + 1.
pub size :: fn(s: *Store, h: u32, limit: int) -> int {
    if h == 0 { return 0 }
    fh := flat(s, h)    // may grow s.ents: read it after the call
    e := s.ents.items[fh]
    tr := tree(s, e.tree)
    if e.list { return size_list(tr, e.idx, limit) }
    return size_node(tr, e.idx, limit)
}

size_node :: fn(tr: Tr, n: u32, limit: int) -> int {
    if n == 0 { return 0 }
    x := nd(tr, n)
    k := 1
    sh := ast.SHAPES[cast(int, x.kind)]
    vals := [3]u32.{ x.a, x.b, x.c }
    for i in 0..3 {
        if k > limit { return k }
        v := vals[i]
        switch sh[i + 1] {
        case 'n': k += size_node(tr, v, limit - k)
        case 'l': k += size_list(tr, v, limit - k)
        case 'q':
            if x.flags & ast.LIST != 0 { k += size_list(tr, v, limit - k) } else { k += size_node(tr, v, limit - k) }
        case 'f':
            k += size_list(tr, tr.t.extra.items[cast(int, v)], limit - k)
            k += size_node(tr, tr.t.extra.items[cast(int, v) + 1], limit - k)
        else:
        }
    }
    return k
}

size_list :: fn(tr: Tr, l: u32, limit: int) -> int {
    k := 0
    for i in 0..ast.list_len(tr.t, l) {
        if k > limit { return k }
        k += size_node(tr, ast.list_at(tr.t, l, i), limit - k)
    }
    return k
}
