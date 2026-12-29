// parse/expr.w: expressions, type expressions and function literals
// (spec §3.3, §3.4, §4).  `tc` is the type-context flag of syn.type_ctx.flag:
// set for parameter, result, field, variant and declared types and enum
// backing types; inherited by sub-expressions except inside parentheses,
// call arguments, index expressions, array lengths and literal elements.

// Can token kind k start an Expr (Appendix B: the FIRST sets of Unary)?
pub starts_expr :: fn(k: Tok) -> bool {
    switch k {
    case .ident, .int_lit, .float_lit, .char_lit, .string_lit, .kw_true, .kw_false, .kw_none,
         .lparen, .dot, .dotbrace, .dollar, .kw_fn, .kw_unsafe, .kw_struct, .kw_enum, .kw_union,
         .kw_distinct, .kw_import, .kw_error, .d_run, .d_system, .d_foreign, .d_export,
         .minus, .bang, .tilde, .amp, .star, .question, .lbrack:
        return true
    else:
        return false
    }
}

// Binary precedence levels (syn.prec.table); 0: not a binary operator.
prec :: fn(k: Tok) -> int {
    switch k {
    case .oror: return 1
    case .andand: return 2
    case .eq, .ne, .lt, .le, .gt, .ge: return 3
    case .plus, .minus, .plus_wrap, .minus_wrap, .pipe, .caret: return 4
    case .star, .slash, .percent, .star_wrap, .shl, .shr, .amp: return 5
    else: return 0
    }
}

// Expr = AndExpr { "||" AndExpr } … (precedence climbing over §3.3).
expr :: fn(p: *Parser, tc: bool) -> u32 {
    if !enter(p) { return 0 }
    e := binary(p, 1, tc)
    leave(p)
    return e
}

binary :: fn(p: *Parser, min: int, tc: bool) -> u32 {
    left := unary(p, tc)
    while !p.failed {
        pr := prec(p.k)
        if pr == 0 || pr < min { break }
        op := p.k
        t := cur(p)
        advance(p)
        right := binary(p, pr + 1, tc)
        left = node_op(p, .binary, op, t, left, right)
        if pr == 3 && prec(p.k) == 3 {
            // syn.expr.cmp_chain: comparisons do not chain
            fail(p, "comparisons cannot be chained; use && and parentheses")
        }
    }
    return left
}

// Unary = PrefixOp Unary | TypePrefix { Suffix } | Operand { Suffix } .
unary :: fn(p: *Parser, tc: bool) -> u32 {
    switch p.k {
    case .minus, .bang, .tilde, .amp:
        op := p.k
        t := cur(p)
        advance(p)
        if !enter(p) { return 0 }
        x := unary(p, tc)
        leave(p)
        return node_op(p, .unary, op, t, x, 0)
    case .star, .question, .lbrack:
        x := type_prefix(p, tc)
        return suffixes(p, x, tc, false)
    else:
        x := operand(p, tc)
        return suffixes(p, x, tc, false)
    }
}

// TypePrefix = TypeOp ( TypePrefix | Operand { PlainSuffix } ) .
// TypeOp = "*" | "?" | "[" [ Expr ] "]" .
type_prefix :: fn(p: *Parser, tc: bool) -> u32 {
    if !enter(p) { return 0 }
    t := cur(p)
    r: u32 = 0
    switch p.k {
    case .star:
        advance(p)
        r = node(p, .ptr_type, t, type_elem(p, tc), 0, 0)
    case .question:
        advance(p)
        r = node(p, .opt_type, t, type_elem(p, tc), 0, 0)
    else:
        advance(p)
        if p.k == .rbrack {
            advance(p)
            r = node(p, .slice_type, t, type_elem(p, tc), 0, 0)
        } else {
            n := expr(p, false)
            _ = expect(p, .rbrack, "']'")
            r = node(p, .array_type, t, n, type_elem(p, tc), 0)
        }
    }
    leave(p)
    return r
}

type_elem :: fn(p: *Parser, tc: bool) -> u32 {
    if p.k == .star || p.k == .question || p.k == .lbrack { return type_prefix(p, tc) }
    x := operand(p, tc)
    return suffixes(p, x, tc, true)
}

// { Suffix } (or { PlainSuffix } if plain_only) applied to x.
suffixes :: fn(p: *Parser, x: u32, tc: bool, plain_only: bool) -> u32 {
    e := x
    while !p.failed {
        t := cur(p)
        switch p.k {
        case .lparen:
            advance(p)
            from := mark(p)
            while p.k != .rparen && !p.failed {
                if p.k == .dotdot {
                    st := cur(p)
                    advance(p)
                    push(p, node(p, .spread, st, expr(p, false), 0, 0))
                } else {
                    push(p, expr(p, false))
                }
                if p.k != .comma { break }
                advance(p)
            }
            args := list(p, from)
            _ = expect(p, .rparen, "',' or ')'")
            e = node(p, .call, t, e, args, 0)
        case .lbrack:
            advance(p)
            if p.k == .dotdot {
                advance(p)
                hi: u32 = 0
                if p.k != .rbrack { hi = expr(p, false) }
                _ = expect(p, .rbrack, "']'")
                e = node(p, .slice_expr, t, e, 0, hi)
            } else {
                lo := expr(p, false)
                if p.k == .dotdot {
                    advance(p)
                    hi: u32 = 0
                    if p.k != .rbrack { hi = expr(p, false) }
                    _ = expect(p, .rbrack, "']'")
                    e = node(p, .slice_expr, t, e, lo, hi)
                } else {
                    _ = expect(p, .rbrack, "']' or '..'")
                    e = node(p, .index, t, e, lo, 0)
                }
            }
        case .dot:
            advance(p)
            name := expect(p, .ident, "a name after '.'")
            e = node(p, .select, name, e, 0, 0)
        case .dotstar:
            advance(p)
            e = node(p, .deref, t, e, 0, 0)
        case .dotbrace:
            if plain_only { return e }
            e = composite(p, e)
        else:
            return e
        }
    }
    return e
}

// Literal = ".{" [ ElemList ] "}" ; Elem = Expr [ "=" Expr ] .
composite :: fn(p: *Parser, ty: u32) -> u32 {
    t := cur(p)
    advance(p)
    if !enter(p) { return 0 }
    from := mark(p)
    while p.k != .rbrace && !p.failed {
        e := expr(p, false)
        if p.k == .assign && !p.failed {
            if kind_of(p, e) != .ident {
                shape(p, 217, first_tok(p, e), "a field name in a literal must be an identifier")
            }
            advance(p)
            v := expr(p, false)
            e = node(p, .field_init, first_tok(p, e), v, 0, 0)
        }
        push(p, e)
        if p.k != .comma { break }
        advance(p)
    }
    elems := list(p, from)
    _ = expect(p, .rbrace, "',' or '}'")
    leave(p)
    return node(p, .composite, t, ty, elems, 0)
}

leaf :: fn(p: *Parser, k: ast.Kind) -> u32 {
    t := cur(p)
    advance(p)
    return node(p, k, t, 0, 0, 0)
}

// Operand (spec §3.3).
operand :: fn(p: *Parser, tc: bool) -> u32 {
    t := cur(p)
    switch p.k {
    case .ident: return leaf(p, .ident)
    case .int_lit: return leaf(p, .int_lit)
    case .float_lit: return leaf(p, .float_lit)
    case .char_lit: return leaf(p, .char_lit)
    case .string_lit: return leaf(p, .string_lit)
    case .kw_true: return leaf(p, .true_lit)
    case .kw_false: return leaf(p, .false_lit)
    case .kw_none: return leaf(p, .none_lit)
    case .lparen:
        advance(p)
        e := expr(p, false)
        _ = expect(p, .rparen, "')'")
        return node(p, .paren, t, e, 0, 0)
    case .dot:
        advance(p)
        name := expect(p, .ident, "a name after '.'")
        return node(p, .implicit_sel, t, name, 0, 0)
    case .dotbrace:
        return composite(p, 0)
    case .dollar:
        advance(p)
        name := expect(p, .ident, "a name after '$'")
        return node(p, .dollar, t, name, 0, 0)
    case .kw_fn:
        return fn_expr(p, tc, false)
    case .kw_unsafe:
        advance(p)
        if p.k != .kw_fn {
            expected(p, "'fn' after 'unsafe'")
            return 0
        }
        return fn_expr(p, tc, true)
    case .kw_struct:
        return struct_type(p)
    case .kw_enum:
        return enum_type(p, tc)
    case .kw_union:
        return union_type(p)
    case .kw_distinct:
        advance(p)
        if !enter(p) { return 0 }
        x := unary(p, tc)
        leave(p)
        return node(p, .distinct_type, t, x, 0, 0)
    case .kw_import:
        advance(p)
        s := expect(p, .string_lit, "the module path (a string literal) after 'import'")
        return node(p, .import_expr, t, s, 0, 0)
    case .kw_error:
        advance(p)
        s := expect(p, .string_lit, "the error message (a string literal) after 'error'")
        return node(p, .error_expr, t, s, 0, 0)
    case .d_run:
        advance(p)
        if !enter(p) { return 0 }
        x := unary(p, tc)
        leave(p)
        return node(p, .run, t, x, 0, 0)
    case .d_system:
        later(p, t, "'#system' is not supported")
        return leaf(p, .system)
    case .d_foreign:
        advance(p)
        s := expect(p, .string_lit, "the symbol name (a string literal) after '#foreign'")
        if !enter(p) { return 0 }
        ty := unary(p, true)
        leave(p)
        if is_variadic_fn(p, ty) && !p.failed {
            vec.push(&p.out.later, p.a, Later.{ tok = t, what = "C variadic functions are not supported", checked = true })
        }
        return node(p, .foreign, t, s, ty, 0)
    case .d_export:
        later(p, t, "'#export' is not supported")
        advance(p)
        s := expect(p, .string_lit, "the symbol name (a string literal) after '#export'")
        if p.k != .kw_fn {
            expected(p, "'fn' after the '#export' name")
            return 0
        }
        f := fn_expr(p, tc, false)
        return node(p, .export_expr, t, s, f, 0)
    else:
        expected(p, "an expression")
        return 0
    }
}

// Is n a function type with a variadic parameter (a C variadic function in
// #foreign, [later])?
is_variadic_fn :: fn(p: *Parser, n: u32) -> bool {
    if n == 0 || kind_of(p, n) != .fn_expr { return false }
    params := p.t.nodes.items[n].a
    for i in 0..ast.list_len(p.t, params) {
        prm := ast.list_at(p.t, params, i)
        if (p.t.nodes.items[prm].flags & ast.VARIADIC) != 0 { return true }
    }
    return false
}

// Param = [ "$" ] IDENT ":" [ ".." ] TypeExpr .
param :: fn(p: *Parser) -> u32 {
    flags: u16 = 0
    if p.k == .dollar {
        flags |= ast.DOLLAR
        advance(p)
    }
    name := expect(p, .ident, "a parameter name")
    _ = expect(p, .colon, "':' after the parameter name")
    if p.k == .dotdot {
        flags |= ast.VARIADIC
        advance(p)
    }
    ty := expr(p, true)
    n := node(p, .param, name, ty, 0, 0)
    set_flags(p, n, flags)
    return n
}

// FnExpr = "fn" "(" [ ParamList ] ")" [ "->" Results ] FnTail .
fn_expr :: fn(p: *Parser, tc: bool, is_unsafe: bool) -> u32 {
    t := cur(p)
    first := cast(u32, p.t.nodes.n)     // the subtree is the nodes first ..= the fn_expr node
    advance(p)
    if !enter(p) { return 0 }
    _ = expect(p, .lparen, "'(' after 'fn'")
    from := mark(p)
    while p.k != .rparen && !p.failed {
        push(p, param(p))
        if p.k != .comma { break }
        advance(p)
    }
    params := list(p, from)
    _ = expect(p, .rparen, "',' or ')'")
    flags: u16 = 0
    if is_unsafe { flags |= ast.UNSAFE }
    results: u32 = 0
    if p.k == .arrow {
        advance(p)
        if p.k == .lparen {
            flags |= ast.RESULTS_PAREN
            named := false
            results, named = result_list(p)
            if named { flags |= ast.RESULTS_NAMED }
        } else {
            f2 := mark(p)
            push(p, expr(p, true))
            results = list(p, f2)
        }
    }
    contracts: u32 = 0
    body: u32 = 0
    if tc {
        flags |= ast.FN_TYPE
    } else {
        f3 := mark(p)
        while !p.failed {
            // syn.fn.skip_semi
            if is_auto_semi(p) {
                nk := peek(p)
                if nk == .kw_requires || nk == .kw_ensures || nk == .lbrace { advance(p) }
            }
            if p.k != .kw_requires && p.k != .kw_ensures { break }
            push(p, contract(p))
        }
        contracts = list(p, f3)
        if p.k == .lbrace {
            body = block(p)
        } else {
            flags |= ast.FN_TYPE
            if contracts != 0 {
                // spec syn.fn.contract_body says "at the first contract
                // keyword"; the conformance tests expect the function's
                // first token (compiler/SPEC-GAPS.md)
                ft := t
                if is_unsafe { ft = t - 1 }
                shape(p, 220, ft, "contracts need a function body")
            }
        }
    }
    leave(p)
    rec := ast.make_record(p.t, p.a, contracts, body, first)
    n := node(p, .fn_expr, t, params, results, rec)
    set_flags(p, n, flags)
    return n
}

// Results = "(" ResultList ")" ; Result = TypeExpr [ ":" TypeExpr ] .
result_list :: fn(p: *Parser) -> (list: u32, named: bool) {
    advance(p)
    from := mark(p)
    if p.k == .rparen {
        expected(p, "a result type")
        return 0, false
    }
    first_named := false
    first := true
    while !p.failed {
        ty := expr(p, true)
        r := ty
        named := false
        if p.k == .colon {
            named = true
            if kind_of(p, ty) != .ident {
                shape(p, 219, first_tok(p, ty), "a result name must be an identifier")
            }
            advance(p)
            ty2 := expr(p, true)
            r = node(p, .result, first_tok(p, ty), ty2, 0, 0)
        }
        if first {
            first_named = named
            first = false
        } else if named != first_named {
            shape(p, 218, first_tok(p, r), "either all results are named or none")
        }
        push(p, r)
        if p.k != .comma { break }
        advance(p)
        if p.k == .rparen { break }
    }
    l := list(p, from)
    _ = expect(p, .rparen, "',' or ')'")
    return l, first_named
}

// Contract = ( "requires" | "ensures" ) [ "audit" ] Expr .
contract :: fn(p: *Parser) -> u32 {
    t := cur(p)
    flags: u16 = 0
    if p.k == .kw_ensures { flags |= ast.ENSURES }
    advance(p)
    if p.k == .kw_audit {
        flags |= ast.AUDIT
        advance(p)
    }
    e := expr(p, false)
    n := node(p, .contract, t, e, 0, 0)
    set_flags(p, n, flags)
    return n
}

// StructType = "struct" "{" FieldList "}" ; Field = [ "pub" ] IDENT ":" TypeExpr .
struct_type :: fn(p: *Parser) -> u32 {
    t := cur(p)
    advance(p)
    if !enter(p) { return 0 }
    _ = expect(p, .lbrace, "'{' after 'struct'")
    from := mark(p)
    need_sep := false
    while !p.failed {
        if p.k == .semi {
            advance(p)
            need_sep = false
            continue
        }
        if need_sep || p.k == .rbrace { break }
        flags: u16 = 0
        if p.k == .kw_pub {
            flags = ast.PUB
            advance(p)
        }
        name := expect(p, .ident, "a field name")
        _ = expect(p, .colon, "':' after the field name")
        ty := expr(p, true)
        f := node(p, .field, name, ty, 0, 0)
        set_flags(p, f, flags)
        push(p, f)
        need_sep = true
    }
    fields := list(p, from)
    _ = expect(p, .rbrace, "';', a new line or '}'")
    leave(p)
    return node(p, .struct_type, t, fields, 0, 0)
}

// EnumType = "enum" [ TypeExpr ] "{" MemberList "}" ; Member = IDENT [ "=" Expr ] .
enum_type :: fn(p: *Parser, tc: bool) -> u32 {
    t := cur(p)
    advance(p)
    if !enter(p) { return 0 }
    backing: u32 = 0
    if p.k != .lbrace { backing = expr(p, true) }
    _ = expect(p, .lbrace, "'{'")
    from := mark(p)
    need_sep := false
    while !p.failed {
        if p.k == .semi {
            advance(p)
            need_sep = false
            continue
        }
        if need_sep || p.k == .rbrace { break }
        name := expect(p, .ident, "a member name")
        v: u32 = 0
        if p.k == .assign {
            advance(p)
            v = expr(p, false)      // syn.type_ctx.reset: member values reset the flag
        }
        push(p, node(p, .member, name, v, 0, 0))
        need_sep = true
    }
    members := list(p, from)
    _ = expect(p, .rbrace, "';', a new line or '}'")
    leave(p)
    return node(p, .enum_type, t, backing, members, 0)
}

// UnionType = "union" "{" VariantList "}" ; Variant = IDENT [ ":" TypeExpr ] .
union_type :: fn(p: *Parser) -> u32 {
    t := cur(p)
    advance(p)
    if !enter(p) { return 0 }
    _ = expect(p, .lbrace, "'{' after 'union'")
    from := mark(p)
    need_sep := false
    while !p.failed {
        if p.k == .semi {
            advance(p)
            need_sep = false
            continue
        }
        if need_sep || p.k == .rbrace { break }
        name := expect(p, .ident, "a variant name")
        ty: u32 = 0
        if p.k == .colon {
            advance(p)
            ty = expr(p, true)
        }
        push(p, node(p, .variant, name, ty, 0, 0))
        need_sep = true
    }
    variants := list(p, from)
    _ = expect(p, .rbrace, "';', a new line or '}'")
    leave(p)
    return node(p, .union_type, t, variants, 0, 0)
}
