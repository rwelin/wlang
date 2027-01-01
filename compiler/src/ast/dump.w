// ast/dump.w: the syntax tree as an s-expression (`w1 dump-ast`), one
// top-level declaration per line.  Used by the parser's tests; the format
// is this compiler's own (not normative).
//
//   (const x (binary + (int 1) (ident y)))
//
// Absent children print as `_`, token children as their text (a name
// that is an unquote as its node), lists as `[...]`, the tags of an item
// (if any) as `#tag [...]` after its other children.
str    :: import "std/str"
intern :: import "intern"

Dumper :: struct {
    t:     *Ast
    lx:    *lex.Lexed
    names: *intern.Interner
    b:     *str.Builder
}

pub dump :: fn(t: *Ast, lx: *lex.Lexed, names: *intern.Interner, b: *str.Builder) {
    d := Dumper.{ t = t, lx = lx, names = names, b = b }
    decls := t.nodes.items[t.root].a
    for i in 0..list_len(t, decls) {
        dnode(&d, list_at(t, decls, i))
        w(&d, "\n")
    }
}

// Dumps a single node into b (for tests).
pub dump_node :: fn(t: *Ast, lx: *lex.Lexed, names: *intern.Interner, b: *str.Builder, n: u32) {
    d := Dumper.{ t = t, lx = lx, names = names, b = b }
    dnode(&d, n)
}

w :: fn(d: *Dumper, s: string) {
    if str.append(d.b, s) != ok { panic("out of memory") }
}

// The text of token t.
wtok :: fn(d: *Dumper, t: u32) {
    if t == 0 {
        w(d, "_")
        return
    }
    tk := d.lx.toks.items[t]
    switch tk.kind {
    case .ident:
        w(d, intern.name(d.names, tk.aux))
    case .int_lit:
        if str.append_int(d.b, cast(i64, d.lx.ints.items[tk.aux] & 0x7FFF_FFFF_FFFF_FFFF)) != ok { panic("out of memory") }
    case .char_lit:
        w(d, "U+")
        if str.append_int(d.b, cast(i64, tk.aux)) != ok { panic("out of memory") }
    case .string_lit:
        w(d, "\"")
        w(d, lex.string_value(d.lx, t))
        w(d, "\"")
    case .unquote:
        dnode(d, unquote_at(d.t, t))
    else:
        w(d, lex.kind_name(tk.kind))
    }
}

wlist :: fn(d: *Dumper, l: u32) {
    w(d, "[")
    for i in 0..list_len(d.t, l) {
        if i > 0 { w(d, " ") }
        dnode(d, list_at(d.t, l, i))
    }
    w(d, "]")
}

kid :: fn(d: *Dumper, n: u32) {
    w(d, " ")
    dnode(d, n)
}

ktok :: fn(d: *Dumper, t: u32) {
    w(d, " ")
    wtok(d, t)
}

klist :: fn(d: *Dumper, l: u32) {
    w(d, " ")
    wlist(d, l)
}

// The names of the node flags the dump shows, by bit (spec-visible syntax
// only: RESULTS_PAREN, RESULTS_NAMED, LIST and NOSCOPE are not shown).
FLAG_NAMES :: [16]string.{ "pub", "()", "&", "else", "audit", "ensures", "unsafe", "type", "", "", "$", "..", "..", "", "", "return" }

// Walks the node by its shape (ast.SHAPES): the flags, the operator, a
// name token, then the children in the order tok, a, b, c.  Per kind only:
// the tags of an item (`#tag [...]` when present), the '}' of a block
// (not shown), the name of a selection (after its base).
dnode :: fn(d: *Dumper, n: u32) {
    if n == 0 {
        w(d, "_")
        return
    }
    x := d.t.nodes.items[n]
    switch x.kind {
    case .ident, .int_lit, .char_lit, .string_lit:
        wtok(d, x.tok)
        return
    case .float_lit:
        sp := d.lx.floats.items[d.lx.toks.items[x.tok].aux]
        w(d, "(float ")
        if str.append_int(d.b, cast(i64, sp.start)) != ok { panic("out of memory") }
        w(d, ")")
        return
    case .true_lit, .false_lit, .none_lit:
        w(d, LABELS[cast(int, x.kind)])
        return
    else:
    }
    w(d, "(")
    w(d, LABELS[cast(int, x.kind)])
    for i in 0..len(FLAG_NAMES) {
        if x.flags & (cast(u16, 1) << cast(u16, i)) != 0 && FLAG_NAMES[i] != "" {
            w(d, " ")
            w(d, FLAG_NAMES[i])
        }
    }
    if x.kind == .binary || x.kind == .unary || x.kind == .op_assign {
        s := lex.kind_name(x.op)
        w(d, " ")
        w(d, s[1..len(s) - 1])     // without the quotes
    }
    sh := SHAPES[cast(int, x.kind)]
    if x.kind != .select && (sh[0] == 'i' || sh[0] == 's') { ktok(d, x.tok) }
    tags := 0
    if x.kind == .const_decl { tags = 3 } else if x.kind == .field || x.kind == .member || x.kind == .variant { tags = 2 }
    vals := [3]u32.{ x.a, x.b, x.c }
    for i in 0..3 {
        v := vals[i]
        if i + 1 == tags {
            if v != 0 {
                w(d, " #tag ")
                wlist(d, v)
            }
            continue
        }
        switch sh[i + 1] {
        case 'n': kid(d, v)
        case 'l': klist(d, v)
        case 'p', 'i', 's':
            if x.kind != .block { ktok(d, v) }
        case 'q':
            if x.flags & LIST != 0 { klist(d, v) } else { kid(d, v) }
        case 'f':
            klist(d, d.t.extra.items[v])
            kid(d, d.t.extra.items[v + 1])
        case 'r':
            kid(d, d.t.extra.items[v])
            kid(d, d.t.extra.items[v + 1])
            klist(d, d.t.extra.items[v + 2])
        else:
        }
    }
    if x.kind == .select { ktok(d, x.tok) }
    w(d, ")")
}

// The dump's name of each kind.
LABELS :: [78]string.{
    "null",
    "file", "const", "var", "test", "insert", "macro", "lint",
    "block", "if", "bind", "while", "for", "head", "parallel", "worker", "reduce",
    "label", "switch", "case", "return", "break", "continue",
    "defer", "unsafe", "unchecked", "assert",
    "expr", "define", "assign", "op_assign", "or_else",
    "ident", "int", "float", "char", "string", "true", "false", "none",
    "paren", "dotname", "lit", "init", "$",
    "fn", "param", "result", "contract",
    "struct", "field", "enum", "member", "union", "variant",
    "distinct", "import", "error", "run", "system", "foreign", "export", "quote", "unquote",
    "unary", "ptr", "opt", "slice", "array",
    "binary", "call", "spread", "index", "slice_expr", "select", "deref",
    "type_ref", "value_ref",
}
