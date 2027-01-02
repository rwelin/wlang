// check/expr.w: expressions (spec §7): operands, literal typing (§7.1),
// selection, indexing, slicing, operators, assignability and the folding
// of comptime-known expressions (§13.2).

pub Mode :: enum u8 {
    err         // erroneous (already reported, or depends on an erroneous declaration)
    novalue     // a call without results
    value
    place       // a value that is a place (§7.11)
    type_       // a type (x = the type)
    module      // a module (x = module index)
    builtin     // a builtin function (x = B)
    multi       // a call with several results (x = the function type)
    generic     // a generic function or type function (x = function index)
    variant     // a union variant constructor with payload (x = union type, y = variant index)
}

// Operand flags.
O_UNTYPED : u8 : 1     // an untyped literal expression (expr.untyped.def)
O_LOCAL   : u8 : 2     // a local-rooted place (fn.pure.local)
O_DIRECT  : u8 : 4     // names a function constant (a direct call; y = function index)
O_CALL    : u8 : 8     // the result of a call (novalue, value or multi; x = the callee's function type)
O_BLANK   : u8 : 16    // the return placeholder `_`
O_OK_LIT  : u8 : 32    // the name `ok`

pub Opnd :: struct {
    pub mode:  Mode
    pub flags: u8
    pub ty:    u32
    pub val:   u32
    pub x:     u32
    pub y:     u32
    pub sym:   u32      // the variable a place is rooted at / the symbol an identifier names
}

err_opnd :: fn() -> Opnd { return Opnd.{ mode = .err, ty = T_ERR } }

value_mode :: fn(o: Opnd) -> bool { return o.mode == .value || o.mode == .place }

value_opnd :: fn(t: u32, v: u32) -> Opnd { return Opnd.{ mode = .value, ty = t, val = v } }

unknown_opnd :: fn() -> Opnd { return Opnd.{ mode = .value, ty = T_UNKNOWN } }

absorbing :: fn(c: *Checker, t: u32) -> bool { return types.is_absorbing(&c.tt, t) }

tkind :: fn(c: *Checker, t: u32) -> types.Kind { return types.kind(&c.tt, t) }

// The kind of t's representation (through distinct).
bkind :: fn(c: *Checker, t: u32) -> types.Kind { return types.kind(&c.tt, types.base(&c.tt, t)) }

elem_of :: fn(c: *Checker, t: u32) -> u32 { return types.get(&c.tt, t).elem }

// Combines operand values for a folded operation: 0 if either is not
// comptime-known, V_DEFER if either is deferred, else 2.
both_known :: fn(a: u32, b: u32) -> u32 {
    if a == 0 || b == 0 { return 0 }
    if a == V_DEFER || b == V_DEFER { return V_DEFER }
    return 2
}

// ---- expressions ---------------------------------------------------------------

// Checks expression n with expected type `expected` (0: none).  Modules,
// builtins, generic functions and variant constructors are rejected here
// (they are valid only as callees or selection bases, see expr1).
expr :: fn(c: *Checker, n: u32, expected: u32) -> Opnd {
    o := expr1(c, n, expected)
    if o.flags & O_DIRECT != 0 && o.mode == .value { ct_use(c, cast(int, o.y), first_tok(c, n)) }   // a function value
    switch o.mode {
    case .module:
        err(c, 311, first_tok(c, n), "a module can only be used as the left operand of '.'")
        return err_opnd()
    case .builtin:
        err(c, 465, first_tok(c, n), "a builtin function can only be called")
        return err_opnd()
    case .generic:
        err(c, 807, generic_name_tok(c, n), "a generic function is not a value")
        return err_opnd()
    case .variant:
        err(c, 455, variant_name_tok(c, n), "this variant has a payload: construct it with '(payload)'")
        return err_opnd()
    else:
    }
    return o
}

// The name token of a variant selection `U.v` / `.v`.
variant_name_tok :: fn(c: *Checker, n: u32) -> u32 {
    nd := node(c, n)
    if nd.kind == .paren { return variant_name_tok(c, nd.a) }
    if nd.kind == .implicit_sel { return nd.a }
    return nd.tok
}

generic_name_tok :: fn(c: *Checker, n: u32) -> u32 {
    nd := node(c, n)
    if nd.kind == .paren { return generic_name_tok(c, nd.a) }
    return nd.tok
}

// expr with annotation of the node.
expr1 :: fn(c: *Checker, n: u32, expected: u32) -> Opnd {
    o := expr2(c, n, expected)
    if o.val == 0 && (o.mode == .value || o.mode == .place) && !ct_ok(c) && ct_only_type(c, o.ty) {
        // a compile-time-only value that is not comptime-known, outside
        // compile-time code (type.type.no_runtime)
        err_at(c, 485, n, msg_type(c, "a value of the compile-time-only type", o.ty, " cannot exist at run time"))
        o = err_opnd()
    }
    c.a_ty[n] = o.ty
    c.a_val[n] = o.val
    if o.mode == .type_ && o.val == 0 && !absorbing(c, o.x) { c.a_val[n] = type_val(c, o.x) }   // for lowering
    if o.sym != 0 { c.a_sym[n] = o.sym }
    return o
}

expr2 :: fn(c: *Checker, n: u32, expected: u32) -> Opnd {
    nd := node(c, n)
    switch nd.kind {
    case .int_lit, .float_lit, .char_lit:
        return untyped(c, n, expected)
    case .ident:
        return ident(c, n, nd)
    case .string_lit:
        return value_opnd(T_STRING, str_val(c, lex.string_value(c.lx, nd.tok)))
    case .true_lit:
        return value_opnd(T_BOOL, c.v_true)
    case .false_lit:
        return value_opnd(T_BOOL, c.v_false)
    case .none_lit:
        if expected != 0 && absorbing(c, expected) { return unknown_opnd() }
        if expected == 0 || tkind(c, expected) != .opt {
            err(c, 451, nd.tok, "'none' needs an expected optional type")
            return err_opnd()
        }
        return value_opnd(expected, new_val(c, Val.{ kind = .opt_none, ty = expected }))
    case .paren:
        if is_untyped(c, n) { return untyped(c, n, expected) }
        o := expr1(c, nd.a, expected)
        if o.mode == .place { o.mode = .value }
        return o
    case .implicit_sel:
        return implicit_sel(c, n, nd, expected)
    case .composite:
        return composite(c, n, nd, expected)
    case .dollar:
        if c.md.gen_sig > 0 {
            // a generic's parameter type in its generic context: the binding
            s := lookup(c, nd.a)
            if s == 0 { return err_opnd() }
            c.a_sym[n] = s
            return sym_opnd(c, s, nd.a, true)
        }
        err(c, 801, nd.tok, "'$' is permitted only in a parameter declaration or parameter type")
        return err_opnd()
    case .fn_expr:
        return fn_literal(c, n, nd)
    case .struct_type, .enum_type, .union_type, .distinct_type:
        return type_opnd(nominal_anon(c, n))
    case .import_expr:
        err(c, 317, nd.tok, "'import' must be the entire initialiser of a module-scope constant")
        return err_opnd()
    case .error_expr:
        err(c, 325, nd.tok, "an error declaration must be the whole value of an untyped module-scope constant")
        return err_opnd()
    case .run:
        c.md.ct_ctx += 1
        o := expr(c, nd.a, expected)
        c.md.ct_ctx -= 1
        if o.mode == .err { return o }
        if o.mode == .type_ { return o }
        o = rvalue(c, o, nd.a)
        if o.mode == .err { return o }
        if !absorbing(c, o.ty) && has_refs(c, o.ty) && o.ty != T_STRING && o.ty != types.T_BYTES {
            err_at(c, 906, nd.a, "a compile-time value containing references cannot be used at run time")
            return err_opnd()
        }
        o.mode = .value
        o.flags = 0
        if known(o.val) { mat_use(c, o.val, first_tok(c, nd.a)) }
        if known(o.val) || absorbing(c, o.ty) { return o }
        if ct_scan(c, nd.a) == 2 {
            err_at(c, 486, nd.a, "the operand of #run must not refer to runtime values")
            return err_opnd()
        }
        v, okv := ct_eval_expr(c, nd.a, o.ty, first_tok(c, nd.a))
        if !okv { return err_opnd() }
        o.val = v
        mat_use(c, v, first_tok(c, nd.a))
        return o
    case .foreign:
        return foreign(c, n, nd)
    case .unary:
        if is_untyped(c, n) { return untyped(c, n, expected) }
        return unary(c, n, nd, expected)
    case .ptr_type, .opt_type, .slice_type, .array_type:
        return type_op(c, n, nd)
    case .binary:
        if is_untyped(c, n) { return untyped(c, n, expected) }
        return binary(c, n, nd, expected)
    case .call:
        return call(c, n, nd, expected)
    case .spread:
        err(c, 481, nd.tok, "a spread '..' is permitted only as the last argument of a variadic call")
        return err_opnd()
    case .index:
        return index(c, n, nd)
    case .slice_expr:
        return slice_expr(c, n, nd)
    case .select:
        return select(c, n, nd)
    case .deref:
        return deref(c, n, nd)
    case .quote:
        return quote(c, n, nd)
    case .insert, .macro_call:
        return expand_expr(c, n, expected)
    case .type_ref:
        return type_opnd(nd.a)
    case .value_ref:
        return value_opnd(nd.b, nd.a)
    else:
        // system, export_expr: [later], rejected before checking
        return err_opnd()
    }
}

// ---- identifiers ------------------------------------------------------------------

ident :: fn(c: *Checker, n: u32, nd: ast.Node) -> Opnd {
    name := tok_name(c, nd.tok)
    if name == c.n_blank {
        err(c, 324, nd.tok, "'_' cannot be read as a value")
        return err_opnd()
    }
    s := lookup(c, nd.tok)
    if s == 0 { return err_opnd() }
    c.a_sym[n] = s
    return sym_opnd(c, s, nd.tok, true)
}

// The operand denoted by symbol s (named at token t of the current file).
sym_opnd :: fn(c: *Checker, s: u32, t: u32, read: bool) -> Opnd {
    k := c.syms.items[s].kind
    if k == .const_ {
        if c.syms.items[s].flags & S_LOCAL == 0 {
            resolve(c, s)
        } else if c.syms.items[s].state == 1 {
            cycle(c, s)
            return err_opnd()
        }
    }
    sy := c.syms.items[s]
    if sy.flags & S_ERR != 0 {
        // the use is silent, so the enclosing body is erroneous without an
        // error in its own unit: keep compile-time execution from lowering it
        // (in statically unreachable code, which is not lowered, it is not)
        if c.fc.fn_ >= 0 && c.md.dead == 0 { c.fns.items[c.fc.fn_].flags |= F_ERRUSE }
        return err_opnd()
    }
    switch sy.kind {
    case .const_:
        if sy.flags & S_GENERIC != 0 { return Opnd.{ mode = .generic, ty = T_UNKNOWN, x = sy.aux, sym = s } }
        if sy.ty == T_TYPE && (sy.val == V_DEFER || dc_active(c) && dc_mask(c, s) != 0) {
            // an unknown type: a pending one of a definition check, such as
            // a type it declares (generic.def.pending; its code is never run,
            // so such a type is not one of the program's)
            o := type_opnd(T_UNKNOWN)
            o.sym = s
            return o
        }
        if sy.ty == T_TYPE && known(sy.val) && c.vals.items[sy.val].kind == .type_ {
            o := type_opnd(cast(u32, c.vals.items[sy.val].bits))
            o.sym = s
            return o
        }
        o := Opnd.{ mode = .value, ty = sy.ty, val = sy.val, sym = s }
        if known(sy.val) && c.vals.items[sy.val].kind == .fn_ {
            o.flags |= O_DIRECT
            o.y = cast(u32, c.vals.items[sy.val].bits)
        }
        return o
    case .module_:
        return Opnd.{ mode = .module, x = sy.aux, sym = s }
    case .var_:
        if read { c.syms.items[s].flags |= S_READ }
        return Opnd.{ mode = .place, ty = sy.ty, flags = O_LOCAL, sym = s }
    case .param, .binding, .result_:
        if sy.kind == .result_ && c.fc.in_old {
            err(c, 606, t, "the operand of 'old' cannot refer to a result")
            return err_opnd()
        }
        return Opnd.{ mode = .value, ty = sy.ty, sym = s }
    case .builtin:
        return Opnd.{ mode = .builtin, x = sy.aux, sym = s }
    case .type_:
        o := type_opnd(cast(u32, c.vals.items[sy.val].bits))
        o.sym = s
        return o
    case .ok_:
        return Opnd.{ mode = .value, ty = T_ERROR, val = sy.val, sym = s, flags = O_OK_LIT }
    else:
        return err_opnd()
    }
}

// ---- untyped literal expressions (§7.1) -----------------------------------------------

is_arith_op :: fn(op: Tok) -> bool {
    switch op {
    case .plus, .minus, .star, .slash, .percent, .plus_wrap, .minus_wrap, .star_wrap,
         .amp, .pipe, .caret, .shl, .shr:
        return true
    else:
        return false
    }
}

// expr.untyped.def
is_untyped :: fn(c: *Checker, n: u32) -> bool {
    nd := node(c, n)
    switch nd.kind {
    case .int_lit, .float_lit, .char_lit: return true
    case .paren: return is_untyped(c, nd.a)
    case .unary: return (nd.op == .minus || nd.op == .tilde) && is_untyped(c, nd.a)
    case .binary: return is_arith_op(nd.op) && is_untyped(c, nd.a) && is_untyped(c, nd.b)
    else: return false
    }
}

// Does an expression need an expected type to be typed (an untyped
// literal, `.m`, `none`, `.{…}`, `.v(payload)`)?
needs_expected :: fn(c: *Checker, n: u32) -> bool {
    nd := node(c, n)
    switch nd.kind {
    case .implicit_sel, .none_lit: return true
    case .composite: return nd.a == 0
    case .paren: return needs_expected(c, nd.a)
    case .call: return node(c, nd.a).kind == .implicit_sel
    else: return is_untyped(c, n)
    }
}

// The literal class of an untyped expression: 0 CHAR, 1 INT, 2 FLOAT (the
// largest of its literals; expr.untyped.class).
lit_class :: fn(c: *Checker, n: u32) -> int {
    nd := node(c, n)
    switch nd.kind {
    case .int_lit: return 1
    case .float_lit: return 2
    case .char_lit: return 0
    case .paren, .unary: return lit_class(c, nd.a)
    else:
        x := lit_class(c, nd.a)
        y := lit_class(c, nd.b)
        if y > x { return y }
        return x
    }
}

// May every literal of untyped expression n take type t (expr.untyped.class)?
may_take :: fn(c: *Checker, n: u32, t: u32) -> bool {
    nd := node(c, n)
    k := bkind(c, t)
    isf := k == .f32 || k == .f64
    switch nd.kind {
    case .int_lit: return types.is_integer_kind(k) || k == .rune || isf
    case .float_lit: return isf
    case .char_lit: return types.is_integer_kind(k) || k == .rune
    case .paren, .unary: return may_take(c, nd.a, t)
    else: return may_take(c, nd.a, t) && may_take(c, nd.b, t)
    }
}

// Does untyped expression n contain a CHAR literal?
has_char :: fn(c: *Checker, n: u32) -> bool {
    nd := node(c, n)
    switch nd.kind {
    case .int_lit, .float_lit: return false
    case .char_lit: return true
    case .paren, .unary: return has_char(c, nd.a)
    else: return has_char(c, nd.a) || has_char(c, nd.b)
    }
}

untyped :: fn(c: *Checker, n: u32, expected: u32) -> Opnd {
    cls := lit_class(c, n)
    if cls == 2 && has_char(c, n) {
        err_at(c, 445, n, "an untyped expression mixes float and character literals")
        return err_opnd()
    }
    t := T_INT
    if cls == 2 { t = types.T_F64 }
    if cls == 0 { t = types.T_RUNE }
    if expected != 0 && !absorbing(c, expected) && expected != T_TYPE && may_take(c, n, expected) { t = expected }
    v := ueval(c, n, t)
    if v == 0 { return err_opnd() }
    return Opnd.{ mode = .value, ty = t, val = v, flags = O_UNTYPED }
}

// Is n a leaf chain: a literal under parentheses and unary minus only?
leaf_chain :: fn(c: *Checker, n: u32) -> bool {
    nd := node(c, n)
    switch nd.kind {
    case .int_lit, .float_lit, .char_lit: return true
    case .paren: return leaf_chain(c, nd.a)
    case .unary: return nd.op == .minus && leaf_chain(c, nd.a)
    else: return false
    }
}

// The exact value of a leaf chain: (negative, magnitude) for INT and CHAR,
// and the float value.
leaf_value :: fn(c: *Checker, n: u32) -> (bool, u64, f64, bool) {
    nd := node(c, n)
    switch nd.kind {
    case .int_lit:
        v := lex.int_value(c.lx, nd.tok)
        return false, v, cast(f64, v), false
    case .char_lit:
        v := cast(u64, c.toks[nd.tok].aux)
        return false, v, cast(f64, v), false
    case .float_lit:
        return false, 0, 0.0, true
    case .paren:
        return leaf_value(c, nd.a)
    else:
        neg, mag, f, isf := leaf_value(c, nd.a)
        if isf || mag != 0 { neg = !neg } else { neg = false }
        return neg, mag, -f, isf
    }
}

fit_error :: fn(c: *Checker, n: u32, t: u32) {
    if c.fit_override != 0 {
        err(c, 416, c.fit_override, "the member's value does not fit the enum's backing type")
        return
    }
    err_at(c, 440, n, msg_type(c, "the literal does not fit in", t, ""))
}

// Evaluates untyped expression n in type t (expr.untyped.binary); 0 after
// an error.
ueval :: fn(c: *Checker, n: u32, t: u32) -> u32 {
    k := bkind(c, t)
    if leaf_chain(c, n) {
        neg, mag, _, isf := leaf_value(c, n)
        if k == .f32 || k == .f64 {
            if !isf {
                // an INT or CHAR must be exactly representable
                if node(c, leaf_lit(c, n)).kind == .char_lit {
                    fit_error(c, n, t)
                    return 0
                }
                x := cast(f64, mag)
                if cast(u64, x) != mag && mag != 0xFFFF_FFFF_FFFF_FFFF {
                    fit_error(c, n, t)
                    return 0
                }
                if mag == 0xFFFF_FFFF_FFFF_FFFF {
                    fit_error(c, n, t)
                    return 0
                }
                if k == .f32 && cast(f64, cast(f32, x)) != x {
                    fit_error(c, n, t)
                    return 0
                }
                if neg { x = -x }
                return float_val(c, t, x)
            }
            // expr.untyped.float_value: rounded once, to t
            bits := 64
            if k == .f32 { bits = 32 }
            digits := lex.float_text(c.lx, c.prog.files.items[c.file].src.bytes, node(c, leaf_lit(c, n)).tok)
            x, fits := flt.float_literal(digits, bits)
            if !fits {
                fit_error(c, n, t)
                return 0
            }
            if neg { x = -x }
            return float_val(c, t, x)
        }
        if isf {
            fit_error(c, n, t)
            return 0
        }
        ik := k
        if k == .rune { ik = .u32 }
        // fit check of the exact value
        if neg {
            if !types.is_signed_kind(ik) {
                fit_error(c, n, t)
                return 0
            }
            w := types.bits(ik)
            lim := cast(u64, 1) << cast(u64, w - 1)
            if mag > lim {
                fit_error(c, n, t)
                return 0
            }
            return int_val(c, t, norm(ik, 0 -% mag))
        }
        w := types.bits(ik)
        lim: u64 = 0xFFFF_FFFF_FFFF_FFFF
        if types.is_signed_kind(ik) {
            lim = (cast(u64, 1) << cast(u64, w - 1)) - 1
        } else if w < 64 {
            lim = (cast(u64, 1) << cast(u64, w)) - 1
        }
        if mag > lim || (k == .rune && (mag > 0x10FFFF || (mag >= 0xD800 && mag <= 0xDFFF))) {
            fit_error(c, n, t)
            return 0
        }
        return int_val(c, t, mag)
    }
    nd := node(c, n)
    if nd.kind == .paren { return ueval(c, nd.a, t) }
    if nd.kind == .unary && nd.op == .tilde {
        // an operation on its operand, in the type taken (expr.untyped.def)
        if !types.is_integer_kind(k) {
            err(c, 446, nd.tok, msg_type(c, "'~' is not defined on", t, ""))
            return 0
        }
        v := ueval(c, nd.a, t)
        if v == 0 { return 0 }
        return int_val(c, t, norm(k, ~c.vals.items[v].bits))
    }
    if nd.kind == .unary {
        v := ueval(c, nd.a, t)
        if v == 0 { return 0 }
        return fold_neg(c, n, nd.tok, t, v)
    }
    // a binary operator
    a := ueval(c, nd.a, t)
    if a == 0 { return 0 }
    b := ueval(c, nd.b, t)
    if b == 0 { return 0 }
    if !arith_defined(c, nd.op, t) {
        err_at(c, 446, n, msg_type(c, "the operator is not defined on", t, ""))
        return 0
    }
    return fold_binary(c, n, nd.op, t, t, a, b)
}

leaf_lit :: fn(c: *Checker, n: u32) -> u32 {
    nd := node(c, n)
    if nd.kind == .paren || nd.kind == .unary { return leaf_lit(c, nd.a) }
    return n
}

// ---- folding ------------------------------------------------------------------------------

// Reports a folding trap at node n (ct.known.fold), unless it is a
// dependent trap of an instantiation (ct.trap.dep): then the fold is left
// unfolded, a run-time operation with constant operands, and false is
// returned (the expression is not comptime-known).
trap_at :: fn(c: *Checker, n: u32, tr: Trap) -> u32 {
    msg := "the comptime-known expression traps (overflow, division or shift)"
    if tr == .bounds { msg = "the comptime-known expression traps (bounds)" }
    if tr == .cast { msg = "the comptime-known expression traps (cast)" }
    if tr == .other { msg = "the comptime-known expression traps" }
    if dep_trap(c, .fold, n, trap_code(tr), msg) == 0 { err_at(c, trap_code(tr), n, msg) }
    return 0
}

// The operand of a folding trap at node n of type t (trap_at): an error, or
// the unfolded operation's value, not comptime-known.
fold_trap :: fn(c: *Checker, n: u32, tr: Trap, t: u32) -> Opnd {
    _ = trap_at(c, n, tr)
    if !unfolded(c, n) { return err_opnd() }
    return value_opnd(t, 0)
}

// Was the fold of node n (current file) left unfolded (trap_at)?
unfolded :: fn(c: *Checker, n: u32) -> bool {
    u := c.fc.unf
    return u != 0 && c.traps.items[cast(int, u)].node == n && c.traps.items[cast(int, u)].file == c.file
}

// Folds `-v` (v of type t) for the expression n with operator token op.
fold_neg :: fn(c: *Checker, n: u32, op: u32, t: u32, v: u32) -> u32 {
    if v == V_DEFER { return V_DEFER }
    k := bkind(c, t)
    x := c.vals.items[v]
    if k == .f32 || k == .f64 { return float_val(c, t, -bitcast(f64, x.bits)) }
    if !types.is_signed_kind(k) {
        err(c, 446, op, msg_type(c, "unary '-' is not defined on", t, ""))
        return 0
    }
    r, tr := int_binop(k, .minus, 0, x.bits)
    if tr != .none_ { return trap_at(c, n, tr) }
    return int_val(c, t, r)
}

// Is the arithmetic/bitwise operator op defined on type t?
arith_defined :: fn(c: *Checker, op: Tok, t: u32) -> bool {
    k := bkind(c, t)
    isf := k == .f32 || k == .f64
    isi := types.is_integer_kind(k)
    switch op {
    case .plus, .minus, .star, .slash, .plus_assign, .minus_assign, .star_assign, .slash_assign:
        return isi || isf
    else:
        return isi
    }
}

// Folds binary operator op on values a (type t) and b (type tb); 0 after
// reporting a trap at n.
fold_binary :: fn(c: *Checker, n: u32, op: Tok, t: u32, tb: u32, a: u32, b: u32) -> u32 {
    s := both_known(a, b)
    if s != 2 { return s }
    x := c.vals.items[a]
    y := c.vals.items[b]
    k := bkind(c, t)
    if k == .f32 || k == .f64 {
        return float_val(c, t, float_binop(op, bitcast(f64, x.bits), bitcast(f64, y.bits)))
    }
    ik := int_kind(c, t)
    if op == .shl || op == .shr || op == .shl_assign || op == .shr_assign {
        r, tr := int_shift(ik, op == .shl || op == .shl_assign, x.bits, int_kind(c, tb), y.bits)
        if tr != .none_ { return trap_at(c, n, tr) }
        return int_val(c, t, r)
    }
    r, tr := int_binop(ik, op, x.bits, y.bits)
    if tr != .none_ { return trap_at(c, n, tr) }
    return int_val(c, t, r)
}

// Equality of two comptime-known values of the same type.
val_eq :: fn(c: *Checker, a: u32, b: u32) -> bool {
    x := c.vals.items[a]
    y := c.vals.items[b]
    if x.kind == .str_ && y.kind == .str_ { return bytes_eq(val_str(c, a), val_str(c, b)) }
    if x.kind == .float_ && y.kind == .float_ { return bitcast(f64, x.bits) == bitcast(f64, y.bits) }
    if x.kind != y.kind { return false }
    if x.kind == .opt_none { return true }
    if x.kind == .opt_some { return val_eq(c, x.a, y.a) }
    return x.bits == y.bits
}

// ---- assignability (expr.assignable) ------------------------------------------------------

// Converts operand o (of expression n) to type t: identity, or the
// implicit conversions of §7.1.4 (wrapping into an optional).  Reports
// E0450 (or a more specific code) at n and returns an error operand.
convert :: fn(c: *Checker, o: Opnd, n: u32, t: u32) -> Opnd {
    switch o.mode {
    case .err: return o
    case .novalue:
        err(c, 463, first_tok(c, n), "the call has no result")
        return err_opnd()
    case .multi:
        err(c, 462, first_tok(c, n), "the call has several results")
        return err_opnd()
    case .type_:
        if t == T_TYPE || absorbing(c, t) {
            r := value_opnd(T_TYPE, type_val(c, o.x))
            return r
        }
        if tkind(c, t) == .opt && elem_of(c, t) == T_TYPE {
            return value_opnd(t, new_val(c, Val.{ kind = .opt_some, ty = t, a = type_val(c, o.x) }))
        }
        err_at(c, 450, n, msg_types(c, "a value of type", T_TYPE, " is not assignable to ", t))
        return err_opnd()
    else:
    }
    r := o
    if r.mode == .place { r.mode = .value }
    if absorbing(c, t) || absorbing(c, o.ty) {
        r.ty = t
        return r
    }
    if o.ty == t { return r }
    if tkind(c, t) == .opt && elem_of(c, t) == o.ty {
        r.ty = t
        if known(o.val) { r.val = new_val(c, Val.{ kind = .opt_some, ty = t, a = o.val }) }
        return r
    }
    err_at(c, 450, n, msg_types(c, "a value of type", o.ty, " is not assignable to ", t))
    return err_opnd()
}

// Checks n with expected type t and converts it to t.
expr_to :: fn(c: *Checker, n: u32, t: u32) -> Opnd {
    o := expr(c, n, t)
    if o.mode == .err { return o }
    return convert(c, o, n, t)
}

// A single runtime value (not a type, module, …): reports the misuse.
rvalue :: fn(c: *Checker, o: Opnd, n: u32) -> Opnd {
    switch o.mode {
    case .novalue:
        err(c, 463, first_tok(c, n), "the call has no result")
        return err_opnd()
    case .multi:
        err(c, 462, first_tok(c, n), "the call has several results")
        return err_opnd()
    case .type_:
        if ct_ok(c) { return value_opnd(T_TYPE, type_val(c, o.x)) }     // ct.only.body
        err_at(c, 485, n, "a type cannot be used as a runtime value")
        return err_opnd()
    else:
        return o
    }
}

// ---- comptime-known requirements ----------------------------------------------------------

// The comptime value of operand o of expression n, which must be
// comptime-known: (value, true), executing n if it needs compile-time
// execution (needs_ct), V_DEFER for an absorbing type, or (0, false)
// after an error (E0486, E09xx).
ct_value :: fn(c: *Checker, o: Opnd, n: u32, what: string) -> (u32, bool) {
    if o.mode == .err { return 0, false }
    if dc_active(c) && (o.val == V_DEFER || o.ty == T_UNKNOWN || pend_mask(c, n) != 0 || dc_code_val(c, o.val)) {
        // in a definition check: pending (generic.def.pending), also when
        // folded (it may hold a function of the check, which never runs)
        if dc_rtdep(c, n, what) { return 0, false }
        return V_DEFER, true
    }
    if absorbing(c, o.ty) { return V_DEFER, true }
    if o.val != 0 { return o.val, true }
    if needs_ct(c, n) {
        // executed at compile time (ct.where.positions)
        if !absorbing(c, o.ty) && has_refs(c, o.ty) && o.ty != T_STRING && o.ty != types.T_BYTES {
            err_at(c, 906, n, "a compile-time value containing references cannot be used at run time")
            return 0, false
        }
        v, okv := ct_eval_expr(c, n, o.ty, first_tok(c, n))
        if !okv { return 0, false }
        c.a_val[n] = v
        return v, true
    }
    if c.md.ibody && fold_needed(c, n, false) { return 0, false }   // a trap statement (ct.trap.dep)
    err_at(c, 486, n, what)
    return 0, false
}

// ---- implicit selectors (§7.3) ------------------------------------------------------------

implicit_sel :: fn(c: *Checker, n: u32, nd: ast.Node, expected: u32) -> Opnd {
    if expected != 0 && absorbing(c, expected) { return unknown_opnd() }
    t := expected
    if t != 0 && tkind(c, t) == .opt { t = elem_of(c, t) }
    if t == 0 || (tkind(c, t) != .enum_t && tkind(c, t) != .union_t) {
        err(c, 451, nd.tok, "'.name' needs an expected enum or union type")
        return err_opnd()
    }
    return type_member(c, t, nd.a, false)
}

// The member or variant named by token name of enum or union t.
type_member :: fn(c: *Checker, t: u32, name: u32, called: bool) -> Opnd {
    nm := tok_name(c, name)
    if types.get(&c.tt, t).flags & types.F_BAD != 0 { return err_opnd() }
    if tkind(c, t) == .enum_t {
        i := types.find_member(&c.tt, t, nm)
        if i < 0 {
            err(c, 453, name, msg_name(c, "the enum has no member", nm, ""))
            return err_opnd()
        }
        return value_opnd(t, int_val(c, t, types.member(&c.tt, t, i).value))
    }
    i := types.find_variant(&c.tt, t, nm)
    if i < 0 {
        err(c, 453, name, msg_name(c, "the union has no variant", nm, ""))
        return err_opnd()
    }
    if types.variant(&c.tt, t, i).ty != 0 {
        return Opnd.{ mode = .variant, ty = t, x = t, y = cast(u32, i) }
    }
    return value_opnd(t, new_val(c, Val.{ kind = .union_, ty = t, bits = cast(u64, i) }))
}

// ---- function literals and #foreign ---------------------------------------------------------

fn_literal :: fn(c: *Checker, n: u32, nd: ast.Node) -> Opnd {
    if nd.flags & ast.FN_TYPE != 0 {
        t := signature(c, n, -1)
        return type_opnd(t)
    }
    if is_generic(c, n) {
        t := nd.tok
        if nd.flags & ast.UNSAFE != 0 { t -= 1 }
        err(c, 808, t, "a generic function literal must be the entire value of a constant declaration")
        return err_opnd()
    }
    fi := new_func(c, 0, n, c.fc.fn_)
    ft := signature(c, n, fi)
    c.fns.items[fi].ty = ft
    v := new_val(c, Val.{ kind = .fn_, ty = ft, bits = cast(u64, fi) })
    if c.fc.fn_ < 0 && c.fc.ty == 0 && c.blocks.n == c.blk_floor {
        // at module scope (e.g. in a constant's initialiser): its own job
        queue_body(c, fi)
    } else {
        fn_body(c, fi)
    }
    if ft == T_ERR { return err_opnd() }
    return Opnd.{ mode = .value, ty = ft, val = v, flags = O_DIRECT, y = cast(u32, fi) }
}

foreign :: fn(c: *Checker, n: u32, nd: ast.Node) -> Opnd {
    tn := node(c, nd.b)
    if tn.kind == .fn_expr && fn_type_variadic(c, nd.b) {
        err(c, 1, nd.tok, "C variadic functions are not supported yet (a [later] feature)")
        return err_opnd()
    }
    t := type_expr(c, nd.b)
    if t == T_ERR { return err_opnd() }
    if absorbing(c, t) { return unknown_opnd() }
    if tkind(c, t) != .func || !types.is_unsafe_fn(&c.tt, t) {
        err_at(c, 704, nd.b, "a #foreign function must have an 'unsafe fn' type")
        return err_opnd()
    }
    fe := node(c, nd.b)
    for i in 0..types.nparams(&c.tt, t) {
        if !types.c_compatible(&c.tt, types.param(&c.tt, t, i)) {
            pn := node(c, ast.list_at(c.t, fe.a, i))
            err_at(c, 705, pn.a, msg_type(c, "the parameter type", types.param(&c.tt, t, i), " is not C-compatible"))
            return err_opnd()
        }
    }
    nr := types.nresults(&c.tt, t)
    for i in 0..nr {
        rt := types.result(&c.tt, t, i)
        rn := ast.list_at(c.t, fe.b, i)
        if node(c, rn).kind == .result { rn = node(c, rn).a }
        if i == 1 {
            err_at(c, 706, rn, "a #foreign function has at most one result")
            return err_opnd()
        }
        if !types.c_compatible(&c.tt, rt) {
            err_at(c, 705, rn, msg_type(c, "the result type", rt, " is not C-compatible"))
            return err_opnd()
        }
    }
    if len(lex.string_value(c.lx, nd.a)) == 0 {
        err(c, 707, nd.a, "the #foreign symbol name must not be empty")
        return err_opnd()
    }
    fi := new_func(c, 0, n, c.fc.fn_)
    c.fns.items[fi].ty = t
    c.fns.items[fi].flags |= F_FOREIGN | F_IMPURE_L
    v := new_val(c, Val.{ kind = .fn_, ty = t, bits = cast(u64, fi) })
    return Opnd.{ mode = .value, ty = t, val = v, flags = O_DIRECT, y = cast(u32, fi) }
}

fn_type_variadic :: fn(c: *Checker, n: u32) -> bool {
    fe := node(c, n)
    for prm in ast.list_items(c.t, fe.a) {
        if node(c, prm).flags & ast.VARIADIC != 0 { return true }
    }
    return false
}

// ---- unary operators -------------------------------------------------------------------------

unary :: fn(c: *Checker, n: u32, nd: ast.Node, expected: u32) -> Opnd {
    if nd.op == .amp { return address(c, n, nd) }
    exp: u32 = 0
    if nd.op != .bang && expected != 0 && !absorbing(c, expected) { exp = expected }   // expr.expected.positions
    o := rvalue(c, expr(c, nd.a, exp), nd.a)
    if o.mode == .err { return o }
    if absorbing(c, o.ty) { return value_opnd(o.ty, 0) }
    k := bkind(c, o.ty)
    switch nd.op {
    case .minus:
        if !types.is_signed_kind(k) && k != .f32 && k != .f64 {
            if k == .rawptr && c.fc.unsafe_lvl == 0 { return rawptr_err(c, nd.tok) }
            err(c, 446, nd.tok, msg_type(c, "unary '-' is not defined on", o.ty, ""))
            return err_opnd()
        }
        v := o.val
        if known(v) {
            v = fold_neg(c, n, nd.tok, o.ty, v)
            if v == 0 && !unfolded(c, n) { return err_opnd() }
        }
        return value_opnd(o.ty, v)
    case .bang:
        if k != .boolean {
            err(c, 446, nd.tok, msg_type(c, "'!' is not defined on", o.ty, ""))
            return err_opnd()
        }
        v := o.val
        if known(v) { v = bool_val(c, c.vals.items[v].bits == 0) }
        return value_opnd(o.ty, v)
    else:
        if !types.is_integer_kind(k) {
            if k == .rawptr && c.fc.unsafe_lvl == 0 { return rawptr_err(c, nd.tok) }
            err(c, 446, nd.tok, msg_type(c, "'~' is not defined on", o.ty, ""))
            return err_opnd()
        }
        v := o.val
        if known(v) { v = int_val(c, o.ty, norm(k, ~c.vals.items[v].bits)) }
        return value_opnd(o.ty, v)
    }
}

rawptr_err :: fn(c: *Checker, t: u32) -> Opnd {
    err(c, 703, t, "this rawptr operation is permitted only in unsafe code")
    return err_opnd()
}

address :: fn(c: *Checker, n: u32, nd: ast.Node) -> Opnd {
    o := expr(c, nd.a, 0)
    if o.mode == .err { return o }
    if o.mode != .place {
        err_at(c, 478, nd.a, "'&' needs an addressable place")
        return err_opnd()
    }
    if o.flags & O_LOCAL != 0 && o.sym != 0 { c.syms.items[o.sym].flags |= S_BOXED }
    if absorbing(c, o.ty) { return value_opnd(o.ty, 0) }
    return value_opnd(types.ptr(&c.tt, o.ty), 0)
}

// ---- binary operators ----------------------------------------------------------------------------

is_cmp :: fn(op: Tok) -> bool {
    return op == .eq || op == .ne || op == .lt || op == .le || op == .gt || op == .ge
}

// Checks the two operands of a binary operator: an operand that needs an
// expected type gets the other's type.
operands :: fn(c: *Checker, a: u32, b: u32) -> (Opnd, Opnd) { return operands_exp(c, a, b, 0) }

// operands with an expected type for the first operand when it is typed
// first (the arguments of min and max, builtin.minmax.expected).
operands_exp :: fn(c: *Checker, a: u32, b: u32, expected: u32) -> (Opnd, Opnd) {
    if needs_expected(c, a) && !needs_expected(c, b) {
        y := rvalue(c, expr(c, b, 0), b)
        if y.mode == .err { return y, y }
        exp: u32 = 0
        if value_mode(y) { exp = y.ty }
        x := rvalue(c, expr(c, a, exp), a)
        return x, y
    }
    x := expr(c, a, expected)
    if x.mode != .type_ { x = rvalue(c, x, a) }
    if x.mode == .err { return x, x }
    exp: u32 = 0
    if value_mode(x) { exp = x.ty }
    y := expr(c, b, exp)
    if y.mode != .type_ { y = rvalue(c, y, b) }
    return x, y
}

binary :: fn(c: *Checker, n: u32, nd: ast.Node, expected: u32) -> Opnd {
    op := nd.op
    if op == .andand || op == .oror {
        x := rvalue(c, expr(c, nd.a, T_BOOL), nd.a)
        if x.mode == .err { return x }
        if c.md.ibody {
            // stmt.reach.static: a comptime-known left operand that decides
            // makes the right one statically unreachable; so does one without
            // a value only because of an unfolded dependent fold (ct.trap.dep)
            if known(x.val) && (c.vals.items[x.val].bits != 0) == (op == .oror) {
                skip_reads(c, nd.a, nd.b)
                return value_opnd(x.ty, x.val)
            }
            if x.val == 0 && header_trap(c, nd.a) {
                skip_reads(c, nd.a, nd.b)
                return value_opnd(x.ty, 0)
            }
        } else if known(x.val) && (c.vals.items[x.val].bits != 0) == (op == .oror) {
            // in a non-generic body the unreachable right operand is checked
            // without reporting its traps (stmt.reach.static)
            c.md.dead += 1
            _ = rvalue(c, expr(c, nd.b, T_BOOL), nd.b)
            c.md.dead -= 1
            return value_opnd(x.ty, x.val)
        }
        // the right operand is an excluded operand (stmt.eval.own)
        u0 := c.fc.unf
        sv := own_begin(c, nd.b, .excl)
        y := rvalue(c, expr(c, nd.b, T_BOOL), nd.b)
        tr := own_end(c, nd.b, sv, .excl)
        // its trap or unfolded fold leaves the value unknown only if the
        // left operand is known (ct.trap.dep); a run-time left operand
        // leaves it unknown anyway
        if !known(x.val) { c.fc.unf = u0 }
        if tr { return value_opnd(T_BOOL, 0) }     // it traps (ct.trap.stmt)
        if y.mode == .err { return y }
        if absorbing(c, x.ty) || absorbing(c, y.ty) { return value_opnd(T_BOOL, 0) }
        if bkind(c, x.ty) != .boolean || bkind(c, y.ty) != .boolean {
            err_at(c, 446, n, "'&&' and '||' are defined on bool only")
            return err_opnd()
        }
        if x.ty != y.ty {
            err_at(c, 445, n, msg_types(c, "the operands have different types", x.ty, " and ", y.ty))
            return err_opnd()
        }
        v: u32 = 0
        s := both_known(x.val, y.val)
        if s == V_DEFER { v = V_DEFER }
        if s == 2 {
            p := c.vals.items[x.val].bits != 0
            q := c.vals.items[y.val].bits != 0
            if op == .andand { v = bool_val(c, p && q) } else { v = bool_val(c, p || q) }
        } else if known(x.val) {
            // short circuit: `false && e`, `true || e`
            p := c.vals.items[x.val].bits != 0
            if op == .andand && !p { v = c.v_false }
            if op == .oror && p { v = c.v_true }
        }
        return value_opnd(x.ty, v)
    }
    // `x == none`
    if (op == .eq || op == .ne) && (is_none(c, nd.a) || is_none(c, nd.b)) {
        return none_cmp(c, n, nd)
    }
    x: Opnd
    y: Opnd
    if op == .shl || op == .shr {
        // expr.expected.shift: the operands supply no expected type to each
        // other; an untyped left operand takes the shift's expected type
        exp: u32 = 0
        if needs_expected(c, nd.a) { exp = expected }
        x = rvalue(c, expr(c, nd.a, exp), nd.a)
        if x.mode == .err { return x }
        y = rvalue(c, expr(c, nd.b, 0), nd.b)
    } else {
        x, y = operands(c, nd.a, nd.b)
    }
    if x.mode == .err { return x }
    if y.mode == .err { return y }
    // type comparisons
    if x.mode == .type_ || y.mode == .type_ {
        if (op == .eq || op == .ne) && x.mode == .type_ && y.mode == .type_ {
            if absorbing(c, x.x) || absorbing(c, y.x) { return value_opnd(T_BOOL, V_DEFER) }
            return value_opnd(T_BOOL, bool_val(c, (x.x == y.x) == (op == .eq)))
        }
        if x.mode == .type_ && y.mode == .type_ {
            err_at(c, 446, n, "the operator is not defined on type")
            return err_opnd()
        }
        if x.mode == .type_ && (y.ty == T_TYPE || absorbing(c, y.ty)) || y.mode == .type_ && (x.ty == T_TYPE || absorbing(c, x.ty)) {
            return value_opnd(T_BOOL, 0)
        }
        err_at(c, 445, n, "the operands have different types")
        return err_opnd()
    }
    if absorbing(c, x.ty) || absorbing(c, y.ty) {
        if is_cmp(op) { return value_opnd(T_BOOL, 0) }
        if op == .shl || op == .shr { return value_opnd(x.ty, 0) }
        return value_opnd(T_UNKNOWN, 0)
    }
    if op == .shl || op == .shr {
        kx := bkind(c, x.ty)
        ky := bkind(c, y.ty)
        if !types.is_integer_kind(kx) || !types.is_integer_kind(ky) {
            if (kx == .rawptr || ky == .rawptr) && c.fc.unsafe_lvl == 0 { return rawptr_err(c, first_tok(c, n)) }
            err_at(c, 446, n, "shifts are defined on integers only")
            return err_opnd()
        }
        v := fold_binary(c, n, op, x.ty, y.ty, x.val, y.val)
        if v == 0 && known(x.val) && known(y.val) && !unfolded(c, n) { return err_opnd() }
        return value_opnd(x.ty, v)
    }
    if (bkind(c, x.ty) == .rawptr || bkind(c, y.ty) == .rawptr) && op != .eq && op != .ne && c.fc.unsafe_lvl == 0 {
        return rawptr_err(c, first_tok(c, n))
    }
    if x.ty != y.ty {
        err_at(c, 445, n, msg_types(c, "the operands have different types", x.ty, " and ", y.ty))
        return err_opnd()
    }
    t := x.ty
    k := bkind(c, t)
    if is_cmp(op) {
        if op == .eq || op == .ne {
            if !eq_defined(c, t) {
                err_at(c, 446, n, msg_type(c, "'==' and '!=' are not defined on", t, ""))
                return err_opnd()
            }
        } else if !types.is_integer_kind(k) && k != .f32 && k != .f64 && k != .rune {
            if k == .rawptr && c.fc.unsafe_lvl == 0 { return rawptr_err(c, first_tok(c, n)) }
            err_at(c, 446, n, msg_type(c, "ordering is not defined on", t, ""))
            return err_opnd()
        }
        v: u32 = 0
        s := both_known(x.val, y.val)
        if s == V_DEFER { v = V_DEFER }
        if s == 2 {
            a := c.vals.items[x.val]
            b := c.vals.items[y.val]
            r := false
            if k == .f32 || k == .f64 {
                r = float_cmp(op, bitcast(f64, a.bits), bitcast(f64, b.bits))
            } else if a.kind == .int_ && b.kind == .int_ {
                r = int_cmp(int_kind(c, t), op, a.bits, b.bits)
            } else {
                r = val_eq(c, x.val, y.val) == (op == .eq)
            }
            v = bool_val(c, r)
        }
        return value_opnd(T_BOOL, v)
    }
    if !arith_defined(c, op, t) {
        if k == .rawptr && c.fc.unsafe_lvl == 0 { return rawptr_err(c, first_tok(c, n)) }
        hint := ""
        if k == .rune { hint = "; runes are not numbers: write cast(int, c) - '0'" }   // type.rune.ops
        err_at(c, 446, n, msg_type(c, "the operator is not defined on", t, hint))
        return err_opnd()
    }
    v := fold_binary(c, n, op, t, t, x.val, y.val)
    if v == 0 && known(x.val) && known(y.val) && !unfolded(c, n) { return err_opnd() }
    return value_opnd(t, v)
}

is_none :: fn(c: *Checker, n: u32) -> bool {
    nd := node(c, n)
    if nd.kind == .paren { return is_none(c, nd.a) }
    return nd.kind == .none_lit
}

// `x == none`, `none != x`.
none_cmp :: fn(c: *Checker, n: u32, nd: ast.Node) -> Opnd {
    other := nd.a
    nn := nd.b
    if is_none(c, nd.a) {
        other = nd.b
        nn = nd.a
    }
    if is_none(c, other) {
        err(c, 451, node(c, leaf_none(c, nd.a)).tok, "'none' needs an expected optional type")
        return err_opnd()
    }
    if other == nd.b {
        // none on the left: the other operand is checked first
    }
    o := rvalue(c, expr(c, other, 0), other)
    if o.mode == .err { return o }
    if absorbing(c, o.ty) { return value_opnd(T_BOOL, 0) }
    if tkind(c, o.ty) != .opt {
        err(c, 451, node(c, leaf_none(c, nn)).tok, "'none' needs an expected optional type")
        return err_opnd()
    }
    set_annot(c, nn, o.ty, 0)
    v: u32 = 0
    if o.val == V_DEFER { v = V_DEFER }
    if known(o.val) {
        is_n := c.vals.items[o.val].kind == .opt_none
        v = bool_val(c, is_n == (nd.op == .eq))
    }
    return value_opnd(T_BOOL, v)
}

leaf_none :: fn(c: *Checker, n: u32) -> u32 {
    nd := node(c, n)
    if nd.kind == .paren { return leaf_none(c, nd.a) }
    return n
}

// expr.op.types: the types `==` is defined on.
eq_defined :: fn(c: *Checker, t: u32) -> bool {
    switch bkind(c, t) {
    case .boolean, .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64, .f32, .f64, .rune, .enum_t,
         .error_val, .string, .ptr, .any, .func, .rawptr, .type_val:
        return true
    case .struct_t:
        return types.base(&c.tt, t) == staticid_type(c)     // ct.registry.opaque
    else:
        return false
    }
}

// ---- selection (§7.2) ----------------------------------------------------------------------------

select :: fn(c: *Checker, n: u32, nd: ast.Node) -> Opnd {
    b := expr1(c, nd.a, 0)
    name := tok_name(c, nd.tok)
    switch b.mode {
    case .err: return b
    case .module:
        s := scope_get(c, cast(int, b.x), name)
        if s == 0 {
            if module_silent(c, cast(int, b.x)) {
                c.units.items[c.unit].err = true
                c.units.items[c.unit].soft = false
                return err_opnd()
            }
            err(c, 312, nd.tok, msg_name(c, "the module has no declaration", name, ""))
            return err_opnd()
        }
        if cast(int, b.x) != c.module && c.syms.items[s].flags & S_PUB == 0 {
            err(c, 313, nd.tok, msg_name(c, "", name, " is not pub in its module"))
            return err_opnd()
        }
        c.a_sym[n] = s
        return sym_opnd(c, s, nd.tok, true)
    case .type_:
        t := b.x
        if absorbing(c, t) { return unknown_opnd() }
        k := tkind(c, t)
        if k == .enum_t || k == .union_t { return type_member(c, t, nd.tok, false) }
        err(c, 453, nd.tok, msg_type(c, "nothing can be selected from the type", t, ""))
        return err_opnd()
    case .builtin, .generic, .variant, .novalue, .multi:
        b = expr_mode_err(c, b, nd.a)
        return b
    else:
    }
    t := b.ty
    if absorbing(c, t) { return Opnd.{ mode = .place, ty = T_UNKNOWN } }
    via_ptr := false
    if tkind(c, t) == .ptr {
        t = elem_of(c, t)
        via_ptr = true
        if absorbing(c, t) { return Opnd.{ mode = .place, ty = T_UNKNOWN } }
        if tkind(c, t) == .ptr {
            err(c, 454, nd.tok, "selection dereferences one level of pointers only")
            return err_opnd()
        }
    }
    bt := types.base(&c.tt, t)
    switch tkind(c, bt) {
    case .struct_t:
        if types.get(&c.tt, bt).flags & types.F_BAD != 0 { return err_opnd() }
        if types.get(&c.tt, bt).flags & types.F_DEFINED == 0 {
            // its fields are needed while it is being defined (decl.order.cycle_uses)
            type_cycle(c, bt)
            return err_opnd()
        }
        i := types.find_field(&c.tt, bt, name)
        if i < 0 {
            err(c, 453, nd.tok, msg_name(c, "the struct has no field", name, ""))
            return err_opnd()
        }
        f := types.field(&c.tt, bt, i).*
        if !f.is_pub && types.get(&c.tt, bt).module != c.module {
            err(c, 314, nd.tok, msg_name(c, "the field", name, " is internal to its module"))
            return err_opnd()
        }
        r := Opnd.{ mode = .value, ty = f.ty, sym = b.sym }
        if via_ptr || b.mode == .place {
            r.mode = .place
            if !via_ptr { r.flags = b.flags & O_LOCAL }
        }
        if !via_ptr && known(b.val) { r.val = agg_elem(c, b.val, i, f.ty) }
        if b.val == V_DEFER && !via_ptr { r.val = V_DEFER }
        return r
    case .union_t:
        if types.get(&c.tt, bt).flags & types.F_BAD != 0 { return err_opnd() }
        i := types.find_variant(&c.tt, bt, name)
        if i < 0 {
            err(c, 453, nd.tok, msg_name(c, "the union has no variant", name, ""))
            return err_opnd()
        }
        vt := types.variant(&c.tt, bt, i).ty
        if vt == 0 || tkind(c, vt) == .opt {
            err(c, 455, nd.tok, "only a variant whose payload is not optional can be inspected with '.'")
            return err_opnd()
        }
        if absorbing(c, vt) { return unknown_opnd() }
        ot := types.opt(&c.tt, vt)
        r := value_opnd(ot, 0)
        if !via_ptr && known(b.val) {
            uv := c.vals.items[b.val]
            if uv.kind == .union_ && uv.bits == cast(u64, i) && uv.a != 0 {
                r.val = new_val(c, Val.{ kind = .opt_some, ty = ot, a = uv.a })
            } else if uv.kind == .union_ {
                r.val = new_val(c, Val.{ kind = .opt_none, ty = ot })
            }
        }
        if b.val == V_DEFER && !via_ptr { r.val = V_DEFER }   // unknown, or pending (generic.def.pending)
        return r
    case .rawptr:
        if c.fc.unsafe_lvl == 0 { return rawptr_err(c, nd.tok) }
    else:
    }
    err(c, 453, nd.tok, msg_type(c, "nothing can be selected from a value of type", b.ty, ""))
    return err_opnd()
}

expr_mode_err :: fn(c: *Checker, o: Opnd, n: u32) -> Opnd {
    switch o.mode {
    case .builtin: err(c, 465, first_tok(c, n), "a builtin function can only be called")
    case .generic: err(c, 807, generic_name_tok(c, n), "a generic function is not a value")
    case .variant: err(c, 455, variant_name_tok(c, n), "this variant has a payload: construct it with '(payload)'")
    case .novalue: err(c, 463, first_tok(c, n), "the call has no result")
    case .multi: err(c, 462, first_tok(c, n), "the call has several results")
    else:
    }
    return err_opnd()
}

// Element i of comptime aggregate value v (whose element type is t).
agg_elem :: fn(c: *Checker, v: u32, i: int, t: u32) -> u32 {
    x := c.vals.items[v]
    if x.kind == .agg && x.b != 0 { return c.velems.items[cast(int, x.a) + i] }   // b == 0: the aggregate zero
    return zero_val(c, t)
}

// The comptime zero value of t (0 if t has none or it is not needed).
zero_val :: fn(c: *Checker, t: u32) -> u32 {
    if absorbing(c, t) { return V_DEFER }
    switch bkind(c, t) {
    case .boolean: return new_val(c, Val.{ kind = .int_, ty = t })
    case .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64, .rune: return int_val(c, t, 0)
    case .f32, .f64: return float_val(c, t, 0.0)
    case .string: return new_val(c, Val.{ kind = .str_, ty = t })
    case .error_val: return new_val(c, Val.{ kind = .err_, ty = t })
    case .opt: return new_val(c, Val.{ kind = .opt_none, ty = t })
    case .enum_t: return int_val(c, t, 0)
    case .union_t:
        vt := types.variant(&c.tt, types.base(&c.tt, t), 0).ty
        pv: u32 = 0
        if vt != 0 { pv = zero_val(c, vt) }
        return new_val(c, Val.{ kind = .union_, ty = t, a = pv })
    else:
        // arrays, structs, slices, rawptr: the aggregate zero (elements by agg_elem)
        return new_val(c, Val.{ kind = .agg, ty = t, a = 0, b = 0 })
    }
}

// ---- indexing and slicing (§7.4, §7.5) ----------------------------------------------------------------

index :: fn(c: *Checker, n: u32, nd: ast.Node) -> Opnd {
    b := expr(c, nd.a, 0)
    if b.mode == .err { return b }
    b = rvalue(c, b, nd.a)
    if b.mode == .err { return b }
    i := rvalue(c, expr(c, nd.b, 0), nd.b)
    if i.mode == .err { return i }
    if absorbing(c, b.ty) { return Opnd.{ mode = .place, ty = T_UNKNOWN } }
    if !absorbing(c, i.ty) && !types.is_integer(&c.tt, i.ty) {
        err_at(c, 457, nd.b, "an index must be an integer")
        return err_opnd()
    }
    t := b.ty
    k := bkind(c, t)
    bt := types.base(&c.tt, t)
    r := Opnd.{ mode = .place, sym = b.sym }
    length: i64 = -1
    switch k {
    case .array:
        r.ty = elem_of(c, bt)
        length = types.get(&c.tt, bt).len
        if b.mode != .place { r.mode = .value } else { r.flags = b.flags & O_LOCAL }
    case .ptr:
        pt := elem_of(c, bt)
        if absorbing(c, pt) { return Opnd.{ mode = .place, ty = T_UNKNOWN } }
        if bkind(c, pt) != .array {
            err_at(c, 456, nd.a, msg_type(c, "a value of type", t, " cannot be indexed"))
            return err_opnd()
        }
        r.ty = elem_of(c, types.base(&c.tt, pt))
        length = types.get(&c.tt, types.base(&c.tt, pt)).len
    case .slice:
        r.ty = elem_of(c, bt)
    case .string:
        r.ty = types.T_U8
        r.mode = .value
        if known(b.val) { length = cast(i64, len(val_str(c, b.val))) }
    case .rawptr:
        if c.fc.unsafe_lvl == 0 { return rawptr_err(c, first_tok(c, n)) }
        err_at(c, 456, nd.a, "a rawptr cannot be indexed (use std/raw)")
        return err_opnd()
    else:
        err_at(c, 456, nd.a, msg_type(c, "a value of type", t, " cannot be indexed"))
        return err_opnd()
    }
    if known(i.val) && length >= 0 && !absorbing(c, i.ty) {
        iv := c.vals.items[i.val].bits
        neg := types.is_signed(&c.tt, i.ty) && bitcast(i64, iv) < 0
        if neg || iv >= cast(u64, length) {
            return fold_trap(c, n, .bounds, r.ty)
        }
        if known(b.val) {
            if k == .string {
                r.val = int_val(c, types.T_U8, cast(u64, val_str(c, b.val)[cast(int, iv)]))
            } else if k == .array {
                r.val = agg_elem(c, b.val, cast(int, iv), r.ty)
            }
        }
    }
    if both_known(b.val, i.val) == V_DEFER && k != .slice && k != .ptr { r.val = V_DEFER }
    return r
}

slice_expr :: fn(c: *Checker, n: u32, nd: ast.Node) -> Opnd {
    b := expr(c, nd.a, 0)
    if b.mode == .err { return b }
    b = rvalue(c, b, nd.a)
    if b.mode == .err { return b }
    lo := Opnd.{ mode = .value, ty = T_INT }
    hi := Opnd.{ mode = .value, ty = T_INT }
    if nd.b != 0 {
        lo = rvalue(c, expr(c, nd.b, 0), nd.b)
        if lo.mode == .err { return lo }
        if !absorbing(c, lo.ty) && !types.is_integer(&c.tt, lo.ty) {
            err_at(c, 457, nd.b, "a slice bound must be an integer")
            return err_opnd()
        }
    }
    if nd.c != 0 {
        hi = rvalue(c, expr(c, nd.c, 0), nd.c)
        if hi.mode == .err { return hi }
        if !absorbing(c, hi.ty) && !types.is_integer(&c.tt, hi.ty) {
            err_at(c, 457, nd.c, "a slice bound must be an integer")
            return err_opnd()
        }
    }
    if absorbing(c, b.ty) { return unknown_opnd() }
    t := b.ty
    bt := types.base(&c.tt, t)
    length: i64 = -1
    rt: u32 = 0
    switch tkind(c, bt) {
    case .slice:
        rt = bt
    case .string:
        rt = T_STRING
        if types.base(&c.tt, t) == types.T_BYTES { rt = types.T_BYTES }   // type.bytes.slice: no boundary checks
        if known(b.val) { length = cast(i64, len(val_str(c, b.val))) }
    case .ptr:
        pt := elem_of(c, bt)
        if absorbing(c, pt) { return unknown_opnd() }
        if bkind(c, pt) != .array {
            err_at(c, 456, nd.a, msg_type(c, "a value of type", t, " cannot be sliced"))
            return err_opnd()
        }
        rt = types.slice(&c.tt, elem_of(c, types.base(&c.tt, pt)))
        length = types.get(&c.tt, types.base(&c.tt, pt)).len
    case .array:
        if b.mode != .place {
            err_at(c, 458, nd.a, "only an array place can be sliced")
            return err_opnd()
        }
        if b.flags & O_LOCAL != 0 && b.sym != 0 { c.syms.items[b.sym].flags |= S_BOXED }
        rt = types.slice(&c.tt, elem_of(c, bt))
        length = types.get(&c.tt, bt).len
    case .rawptr:
        if c.fc.unsafe_lvl == 0 { return rawptr_err(c, first_tok(c, n)) }
        err_at(c, 456, nd.a, "a rawptr cannot be sliced")
        return err_opnd()
    else:
        err_at(c, 456, nd.a, msg_type(c, "a value of type", t, " cannot be sliced"))
        return err_opnd()
    }
    // compile-time bounds (ct.known.fold)
    if length >= 0 {
        l: i64 = 0
        h: i64 = length
        lk := nd.b == 0 || known(lo.val)
        hk := nd.c == 0 || known(hi.val)
        if nd.b != 0 && known(lo.val) { l = bitcast(i64, c.vals.items[lo.val].bits) }
        if nd.c != 0 && known(hi.val) { h = bitcast(i64, c.vals.items[hi.val].bits) }
        if nd.b != 0 && known(lo.val) && !types.is_signed(&c.tt, lo.ty) && l < 0 { l = length + 1 }
        if nd.c != 0 && known(hi.val) && !types.is_signed(&c.tt, hi.ty) && h < 0 { h = length + 1 }
        if lk && hk {
            if l < 0 || l > h || h > length {
                return fold_trap(c, n, .bounds, rt)
            }
            if known(b.val) && rt == T_STRING {
                s := val_str(c, b.val)
                if (l < length && s[cast(int, l)] & 0xC0 == 0x80) || (h < length && s[cast(int, h)] & 0xC0 == 0x80) {
                    return fold_trap(c, n, .bounds, rt)
                }
                return value_opnd(T_STRING, str_val_bytes(c, s[cast(int, l)..cast(int, h)]))
            }
            if known(b.val) && rt == types.T_BYTES {
                return value_opnd(rt, retype(c, str_val_bytes(c, val_str(c, b.val)[cast(int, l)..cast(int, h)]), rt))
            }
        } else if lk && (l < 0 || l > length) {
            return fold_trap(c, n, .bounds, rt)
        } else if hk && (h < 0 || h > length) {
            return fold_trap(c, n, .bounds, rt)
        }
    }
    return value_opnd(rt, 0)
}

str_val_bytes :: fn(c: *Checker, s: []u8) -> u32 {
    start := c.vbytes.n
    for i in 0..len(s) { vec.push(&c.vbytes, c.a, s[i]) }
    return new_val(c, Val.{ kind = .str_, ty = T_STRING, a = cast(u32, start), b = cast(u32, len(s)) })
}

deref :: fn(c: *Checker, n: u32, nd: ast.Node) -> Opnd {
    b := rvalue(c, expr(c, nd.a, 0), nd.a)
    if b.mode == .err { return b }
    if absorbing(c, b.ty) { return Opnd.{ mode = .place, ty = T_UNKNOWN } }
    k := bkind(c, b.ty)
    if k == .rawptr && c.fc.unsafe_lvl == 0 { return rawptr_err(c, first_tok(c, n)) }
    if k != .ptr {
        err_at(c, 446, n, msg_type(c, "'.*' is not defined on", b.ty, ""))
        return err_opnd()
    }
    return Opnd.{ mode = .place, ty = elem_of(c, types.base(&c.tt, b.ty)), sym = b.sym }
}

bytes_eq :: fn(x: []u8, y: []u8) -> bool {
    if len(x) != len(y) { return false }
    for i in 0..len(x) {
        if x[i] != y[i] { return false }
    }
    return true
}
