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

op :: fn(d: *Dumper, k: lex.Tok) {
    s := lex.kind_name(k)
    w(d, s[1..len(s) - 1])     // without the quotes
}

flag :: fn(d: *Dumper, n: Node, f: u16, s: string) {
    if (n.flags & f) != 0 {
        w(d, " ")
        w(d, s)
    }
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

ktags :: fn(d: *Dumper, l: u32) {
    if l == 0 { return }
    w(d, " #tag ")
    wlist(d, l)
}

dnode :: fn(d: *Dumper, n: u32) {
    if n == 0 {
        w(d, "_")
        return
    }
    x := d.t.nodes.items[n]
    switch x.kind {
    case .ident, .int_lit, .float_lit, .char_lit, .string_lit:
        if x.kind == .float_lit {
            sp := d.lx.floats.items[d.lx.toks.items[x.tok].aux]
            w(d, "(float ")
            if str.append_int(d.b, cast(i64, sp.start)) != ok { panic("out of memory") }
            w(d, ")")
            return
        }
        wtok(d, x.tok)
        return
    case .true_lit:
        w(d, "true")
        return
    case .false_lit:
        w(d, "false")
        return
    case .none_lit:
        w(d, "none")
        return
    else:
    }
    w(d, "(")
    w(d, kind_label(x.kind))
    switch x.kind {
    case .file:
        klist(d, x.a)
    case .const_decl, .var_decl:
        flag(d, x, PUB, "pub")
        ktok(d, x.tok)
        kid(d, x.a)
        kid(d, x.b)
        if x.kind == .const_decl { ktags(d, x.c) }
    case .test_decl:
        ktok(d, x.tok)
        flag(d, x, PARENS, "()")
        kid(d, x.a)
        kid(d, x.b)
    case .insert, .lint_decl, .defer_stmt, .unsafe_block, .unchecked, .paren, .distinct_type, .run,
         .spread, .deref, .ptr_type, .opt_type, .slice_type, .expr_stmt:
        kid(d, x.a)
    case .macro_call:
        kid(d, x.a)
        klist(d, x.b)
        kid(d, x.c)
    case .quote:
        if (x.flags & LIST) != 0 { klist(d, x.a) } else { kid(d, x.a) }
    case .unquote:
        flag(d, x, SPLICE, "..")
        kid(d, x.a)
    case .block:
        klist(d, x.a)
    case .if_stmt:
        kid(d, x.a)
        kid(d, x.b)
        kid(d, x.c)
    case .cond_bind:
        ktok(d, x.tok)
        kid(d, x.a)
    case .while_stmt, .for_stmt, .index, .array_type:
        kid(d, x.a)
        kid(d, x.b)
    case .for_head:
        flag(d, x, REF, "&")
        ktok(d, x.tok)
        ktok(d, x.a)
        kid(d, x.b)
        kid(d, x.c)
    case .parallel_stmt:
        kid(d, x.a)
        kid(d, x.b)
        kid(d, d.t.extra.items[x.c + 1])
        klist(d, d.t.extra.items[x.c + 2])
        kid(d, d.t.extra.items[x.c])
    case .worker_clause:
        ktok(d, x.a)
        kid(d, x.b)
    case .reduction:
        ktok(d, x.a)
        ktok(d, x.b)
    case .labeled:
        ktok(d, x.tok)
        kid(d, x.a)
    case .switch_stmt:
        kid(d, x.a)
        klist(d, x.b)
    case .case_clause:
        flag(d, x, ELSE, "else")
        if (x.flags & ELSE) == 0 { klist(d, x.a) }
        klist(d, x.b)
    case .return_stmt:
        klist(d, x.a)
    case .break_stmt, .continue_stmt:
        ktok(d, x.a)
    case .assert_stmt:
        flag(d, x, AUDIT, "audit")
        kid(d, x.a)
        ktok(d, x.b)
        klist(d, x.c)
    case .define, .assign:
        klist(d, x.a)
        klist(d, x.b)
    case .or_else:
        kid(d, x.a)
        klist(d, x.c)
        kid(d, x.b)
    case .op_assign, .binary, .unary:
        w(d, " ")
        op(d, x.op)
        kid(d, x.a)
        if x.kind != .unary { kid(d, x.b) }
    case .implicit_sel, .dollar:
        ktok(d, x.a)
    case .composite:
        kid(d, x.a)
        klist(d, x.b)
    case .field_init, .result:
        ktok(d, x.tok)
        kid(d, x.a)
    case .member, .variant:
        ktok(d, x.tok)
        kid(d, x.a)
        ktags(d, x.b)
    case .fn_expr:
        flag(d, x, UNSAFE, "unsafe")
        flag(d, x, FN_TYPE, "type")
        klist(d, x.a)
        klist(d, x.b)
        klist(d, d.t.extra.items[x.c])
        kid(d, d.t.extra.items[x.c + 1])
    case .param:
        flag(d, x, DOLLAR, "$")
        flag(d, x, VARIADIC, "..")
        ktok(d, x.tok)
        kid(d, x.a)
    case .contract:
        flag(d, x, ENSURES, "ensures")
        flag(d, x, AUDIT, "audit")
        kid(d, x.a)
    case .struct_type, .union_type:
        klist(d, x.a)
    case .field:
        flag(d, x, PUB, "pub")
        ktok(d, x.tok)
        kid(d, x.a)
        ktags(d, x.b)
    case .enum_type:
        kid(d, x.a)
        klist(d, x.b)
    case .import_expr, .error_expr:
        ktok(d, x.a)
    case .system:
    case .foreign, .export_expr:
        ktok(d, x.a)
        kid(d, x.b)
    case .call:
        kid(d, x.a)
        klist(d, x.b)
    case .slice_expr:
        kid(d, x.a)
        kid(d, x.b)
        kid(d, x.c)
    case .select:
        kid(d, x.a)
        ktok(d, x.tok)
    else:
    }
    w(d, ")")
}

kind_label :: fn(k: Kind) -> string {
    switch k {
    case .null: return "null"
    case .file: return "file"
    case .const_decl: return "const"
    case .var_decl: return "var"
    case .test_decl: return "test"
    case .insert: return "insert"
    case .macro_call: return "macro"
    case .lint_decl: return "lint"
    case .block: return "block"
    case .if_stmt: return "if"
    case .cond_bind: return "bind"
    case .while_stmt: return "while"
    case .for_stmt: return "for"
    case .for_head: return "head"
    case .parallel_stmt: return "parallel"
    case .worker_clause: return "worker"
    case .reduction: return "reduce"
    case .labeled: return "label"
    case .switch_stmt: return "switch"
    case .case_clause: return "case"
    case .return_stmt: return "return"
    case .break_stmt: return "break"
    case .continue_stmt: return "continue"
    case .defer_stmt: return "defer"
    case .unsafe_block: return "unsafe"
    case .unchecked: return "unchecked"
    case .assert_stmt: return "assert"
    case .expr_stmt: return "expr"
    case .define: return "define"
    case .assign: return "assign"
    case .op_assign: return "op_assign"
    case .or_else: return "or_else"
    case .ident: return "ident"
    case .int_lit: return "int"
    case .float_lit: return "float"
    case .char_lit: return "char"
    case .string_lit: return "string"
    case .true_lit: return "true"
    case .false_lit: return "false"
    case .none_lit: return "none"
    case .paren: return "paren"
    case .implicit_sel: return "dotname"
    case .composite: return "lit"
    case .field_init: return "init"
    case .dollar: return "$"
    case .fn_expr: return "fn"
    case .param: return "param"
    case .result: return "result"
    case .contract: return "contract"
    case .struct_type: return "struct"
    case .field: return "field"
    case .enum_type: return "enum"
    case .member: return "member"
    case .union_type: return "union"
    case .variant: return "variant"
    case .distinct_type: return "distinct"
    case .import_expr: return "import"
    case .error_expr: return "error"
    case .run: return "run"
    case .system: return "system"
    case .foreign: return "foreign"
    case .export_expr: return "export"
    case .quote: return "quote"
    case .unquote: return "unquote"
    case .unary: return "unary"
    case .ptr_type: return "ptr"
    case .opt_type: return "opt"
    case .slice_type: return "slice"
    case .array_type: return "array"
    case .binary: return "binary"
    case .call: return "call"
    case .spread: return "spread"
    case .index: return "index"
    case .slice_expr: return "slice_expr"
    case .select: return "select"
    case .deref: return "deref"
    case .type_ref: return "type_ref"
    case .value_ref: return "value_ref"
    }
}
