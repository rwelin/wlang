/* check_stmt.c - statements (spec 8), function bodies and contracts (spec 9),
 * terminating-statement analysis (8.10). */
#include <stdio.h>
#include <string.h>
#include "checkint.h"

static U32 block_mark;      /* scope mark of the innermost block */

static int stmt(U32 n);

/* ---- functions ---- */

U32 new_func(U32 n, U32 sym, U32 type)
{
    Func *fu;
    U32 id, i;
    if (prog.nfuncs == prog.capfuncs)
        prog.funcs = (Func *)grow_array(prog.funcs, &prog.capfuncs, prog.nfuncs + 1, sizeof(Func));
    id = prog.nfuncs++;
    fu = &prog.funcs[id];
    memset(fu, 0, sizeof *fu);
    fu->file = ck.file;
    fu->node = n;
    fu->sym = sym;
    fu->type = type;
    fu->module = ck.module;
    fu->parent = ck.fn ? ck.fn->func : 0;
    if (!fu->parent && ck.job && ck.jobs[ck.job].kind == JOB_DECL)
        fu->owner = ck.jobs[ck.job].sym;
    fu->ann = ck.ann;
    if (ND(n).kind == N_FN) {
        U32 cl = XL(ND(n).c);
        if (ND(n).flags & FN_UNSAFE) {
            fu->flags |= FN_F_UNSAFE | FN_F_LOCAL_IMPURE;
            fu->reason = IMP_UNSAFE_FN;
            fu->rfile = ck.file;
            fu->roff = ck.toks[ND(n).tok].off;
        }
        for (i = 0; i < LLEN(cl); i++)
            if (!(ND(LAT(cl, i)).flags & CONTRACT_ENSURES))
                fu->contracts++;
    } else {
        fu->flags |= FN_F_TEST;
    }
    return id;
}

/* The '}' matching the '{' at token open. */
static U32 closing_brace(U32 open)
{
    U32 t = open, depth = 0;
    for (;; t++) {
        int k = ck.toks[t].kind;
        if (k == T_LBRACE || k == T_DOTBRACE)
            depth++;
        else if (k == T_RBRACE && --depth == 0)
            return t;
        else if (k == T_EOF)
            return open;
    }
}

U32 check_fn_body(U32 func)
{
    Func *fu = &prog.funcs[func];
    U32 n = fu->node, ft = fu->type, mark, body, i, saved_block = block_mark;
    FnCtx fc, *saved_fn = ck.fn;
    int saved_pure = ck.pure, saved_const = ck.const_ctx, saved_ens = ck.in_ensures, saved_old = ck.in_old;
    int term;
    memset(&fc, 0, sizeof fc);
    fc.func = func;
    fc.type = ft;
    fc.outer = ck.fn;
    fc.unsafe_depth = (fu->flags & FN_F_UNSAFE) ? 1 : 0;
    fc.loop_base = ck.nloops;
    fc.is_test = (fu->flags & FN_F_TEST) != 0;
    ck.fn = &fc;
    ck.const_ctx = 0;
    ck.pure = PURE_NONE;
    ck.in_ensures = ck.in_old = 0;
    mark = scope_mark();
    block_mark = mark;
    if (ND(n).kind == N_TEST) {
        U32 p = ND(n).b;
        body = ND(n).c;
        if (p) {
            U32 s = sym_new(SK_PARAM, TOKNAME(ND(p).a), ND(p).a, p, LIST_AT(TYPE(ft)->a, 0));
            declare_local(s);
            ANN_REF(p) = s;
            ann_set(p, prog.syms[s].type, 0);
        }
    } else {
        U32 params = ND(n).a, pl = TYPE(ft)->a, cl = XL(ND(n).c), rl = TYPE(ft)->b, np = 0;
        body = XL(ND(n).c + 1);
        for (i = 0; i < LLEN(params); i++) {
            U32 p = LAT(params, i), pt, s;
            if ((fu->flags & FN_F_INST) && (ND(p).flags & PARAM_POLY)) {
                ANN_KIND(p) = RK_CTPARAM;   /* bound by inst_bind_args */
                continue;
            }
            pt = LIST_AT(pl, np++);
            if (ND(p).flags & PARAM_VARIADIC)
                pt = type_slice(pt);
            s = sym_new(SK_PARAM, TOKNAME(ND(p).a), ND(p).a, p, pt);
            declare_local(s);
            ANN_REF(p) = s;
            ann_set(p, pt, 0);
        }
        for (i = 0; i < LLEN(cl); i++) {
            U32 c = LAT(cl, i), t, rmark = scope_mark();
            if (ND(c).flags & CONTRACT_ENSURES) {
                U32 results = ND(n).b, j;
                if (ND(n).flags & FN_NAMED_RESULTS) {
                    for (j = 0; j < LLEN(results); j++) {
                        U32 r = LAT(results, j);
                        U32 s = sym_new(SK_RESULT, TOKNAME(ND(r).a), ND(r).a, r, LIST_AT(rl, j));
                        declare_local(s);
                        ANN_REF(r) = s;
                    }
                }
                ck.in_ensures = 1;
            }
            ck.pure = PURE_CONTRACT;
            if (!(ND(c).flags & (CONTRACT_ENSURES | CONTRACT_AUDIT))) {
                ck.req_track = 1;
                ck.req_mask = ck.req_var_refs = ck.req_var_len = 0;
            }
            t = expr_value(ND(c).a, TID_BOOL);
            if (TKIND(type_base(t)) != TY_BOOL)
                cerr_node(ND(c).a, 601, "a contract must be a 'bool' expression, not '%s'", type_str(t));
            if (ck.req_track) {
                /* for the constant-argument pass (spec 9.5) */
                if (ck.req_var_refs != ck.req_var_len)
                    ck.req_mask |= REQ_VAR_OTHER;
                ANN_REF(c) = ck.req_mask;
                ANN_KIND(c) = 1;
                ck.req_track = 0;
                fu = &prog.funcs[func];
                if (fu->nreq < 4)
                    fu->reqm[fu->nreq] = ck.req_mask;
                fu->nreq++;
            }
            ck.pure = PURE_NONE;
            ck.in_ensures = 0;
            scope_pop(rmark);
        }
    }
    term = check_block(body);
    if (!fc.is_test && LIST_LEN(TYPE(ft)->b) > 0 && !term) {
        U32 close = closing_brace(ND(body).tok);
        if (fu->sym)
            cerr_tok(close, 513, "missing return: function '%s' can reach the end of its body", nm(prog.syms[fu->sym].name));
        cerr_tok(close, 513, "missing return: the function can reach the end of its body");
    }
    scope_pop(mark);
    ck.fn = saved_fn;
    ck.pure = saved_pure;
    ck.const_ctx = saved_const;
    ck.in_ensures = saved_ens;
    ck.in_old = saved_old;
    block_mark = saved_block;
    prog.funcs[func].flags |= FN_F_CHECKED;
    return func;
}

U32 check_fn_literal(U32 n, U32 sym)
{
    U32 t = fn_signature(n, 1), func = new_func(n, sym, t);
    if (sym) {
        prog.syms[sym].type = t;
        prog.syms[sym].val = val_simple(VK_FN, t, func, 0);
        prog.syms[sym].state = SS_DONE;
    }
    ANN_REF(n) = func;
    ann_set(n, t, val_simple(VK_FN, t, func, 0));
    check_fn_body(func);
    return func;
}

/* ---- helpers ---- */

static int has_error(U32 t)
{
    U32 i;
    if (t == TID_ERROR)
        return 1;
    if (TKIND(t) == TY_TUPLE)
        for (i = 0; i < LIST_LEN(TYPE(t)->a); i++)
            if (LIST_AT(TYPE(t)->a, i) == TID_ERROR)
                return 1;
    return 0;
}

/* The types the single call e on the right of `:=`/`=` supplies to nl > 1
 * left elements (stmt.define.multi, err.detail.bind): its results, plus
 * the detail result when nl is one more than their number; else 0. */
static U32 multi_values(U32 e, U32 t, U32 nl)
{
    U32 n = TKIND(t) == TY_TUPLE ? LIST_LEN(TYPE(t)->a) : t == TID_VOID ? 0 : 1, d, i, mark;
    if (n == nl)
        return t;
    if (n + 1 != nl || !(d = fn_detail(call_fn_type(e))))
        return 0;
    mark = ck.nscratch;
    for (i = 0; i < n; i++)
        push_scratch(n == 1 ? t : LIST_AT(TYPE(t)->a, i));
    push_scratch(d);
    t = type_tuple(ck.scratch + mark, nl);
    ck.nscratch = mark;
    return t;
}

static void runtime_var_type(U32 t, U32 node, U32 name)
{
    if (t == TID_VOID)
        cerr_node(node, 463, "this call does not produce a value");
    if (type_contains_type(t))
        cerr_node(node, 485, "variable '%s' cannot have type '%s' (types exist only at compile time; use a constant)",
                  nm(name), type_str(t));
}

/* Symbol of `name` declared in the innermost block, or 0. */
static U32 in_this_block(U32 name)
{
    U32 i;
    for (i = ck.nss; i > block_mark; i--)
        if (ck.ss[i - 1].name == name)
            return ck.bind[name];
    return 0;
}

int check_block(U32 n)
{
    U32 mark = scope_mark(), saved = block_mark;
    int t;
    block_mark = mark;
    t = check_stmt_list(ND(n).a);
    scope_pop(mark);
    block_mark = saved;
    return t;
}

int check_stmt_list(U32 list)
{
    U32 i;
    int term = 0;
    for (i = 0; i < LLEN(list); i++)
        term = stmt(LAT(list, i));
    return term;
}

/* ---- declarations and assignments ---- */

static void check_define(U32 n)
{
    U32 lhs = ND(n).a, rhs = ND(n).b, nl = LLEN(lhs), nr = LLEN(rhs), i, anynew = 0;
    U32 tup = 0, mark = ck.nscratch;
    if (nr == 1 && nl > 1) {
        U32 t = expr(LAT(rhs, 0), 0);
        tup = multi_values(LAT(rhs, 0), t, nl);
        if (!tup)
            cerr_node(LAT(lhs, 0), 526, "assignment mismatch: %lu variables but the right side produces %lu value%s",
                      (unsigned long)nl, (unsigned long)(TKIND(t) == TY_TUPLE ? LIST_LEN(TYPE(t)->a) : t == TID_VOID ? 0 : 1),
                      TKIND(t) == TY_TUPLE || t == TID_VOID ? "s" : "");
    } else if (nr != nl) {
        cerr_node(LAT(lhs, 0), 526, "assignment mismatch: %lu variables but %lu values", (unsigned long)nl, (unsigned long)nr);
    }
    for (i = 0; i < nl; i++) {
        U32 l = LAT(lhs, i), name = TOKNAME(ND(l).tok), old = 0, t;
        if (name != ck.names_blank)
            old = in_this_block(name);
        if (old && prog.syms[old].kind != SK_VAR)
            cerr_node(l, 477, "'%s' is not a variable and cannot be assigned", nm(name));
        if (tup) {
            t = LIST_AT(TYPE(tup)->a, i);
            if (old && t != prog.syms[old].type)
                cerr_node(LAT(rhs, 0), 450, "cannot assign a value of type '%s' to '%s' of type '%s'", type_str(t), nm(name),
                          type_str(prog.syms[old].type));
        } else if (old) {
            t = expr_to(LAT(rhs, i), prog.syms[old].type, "assignment");
        } else {
            t = expr_value(LAT(rhs, i), 0);
        }
        push_scratch(t);
        push_scratch(old);
    }
    for (i = 0; i < nl; i++) {
        U32 l = LAT(lhs, i), name = TOKNAME(ND(l).tok), t = ck.scratch[mark + 2 * i], old = ck.scratch[mark + 2 * i + 1];
        if (name == ck.names_blank) {
            ann_set(l, t, 0);
            continue;
        }
        if (old) {
            ANN_REF(l) = old;
            ann_set(l, t, 0);
            continue;
        }
        runtime_var_type(t, tup ? LAT(rhs, 0) : LAT(rhs, i), name);
        {
            U32 s = sym_new(SK_VAR, name, ND(l).tok, l, t);
            declare_local(s);
            ANN_REF(l) = s;
            ANN_KIND(l) = RK_DECLARE;
            ann_set(l, t, 0);
            anynew = 1;
        }
    }
    ck.nscratch = mark;
    if (!anynew)
        cerr_node(LAT(lhs, 0), 525, "no new variables on the left of ':=' (use '=' to assign)");
}

static void write_place(U32 l, Place *pl)
{
    if (!pl->local_rooted)
        mark_impure(IMP_WRITE, l, place_name(l));
}

static void check_assign(U32 n)
{
    U32 lhs = ND(n).a, rhs = ND(n).b, nl = LLEN(lhs), nr = LLEN(rhs), i, mark = ck.nscratch;
    for (i = 0; i < nl; i++) {
        U32 l = LAT(lhs, i), t = 0;
        if (!is_blank(l)) {
            Place pl;
            t = check_place(l, &pl, 0, "assign to");
            write_place(l, &pl);
        }
        push_scratch(t);
    }
    if (nr == 1 && nl > 1) {
        U32 t0 = expr(LAT(rhs, 0), 0), t = multi_values(LAT(rhs, 0), t0, nl);
        if (!t)
            cerr_node(LAT(lhs, 0), 526, "assignment mismatch: %lu places but the right side produces %lu value%s",
                      (unsigned long)nl, (unsigned long)(TKIND(t0) == TY_TUPLE ? LIST_LEN(TYPE(t0)->a) : t0 == TID_VOID ? 0 : 1),
                      TKIND(t0) == TY_TUPLE || t0 == TID_VOID ? "s" : "");
        for (i = 0; i < nl; i++) {
            U32 lt = ck.scratch[mark + i], et = LIST_AT(TYPE(t)->a, i);
            if (lt && lt != et)
                cerr_node(LAT(rhs, 0), 450, "cannot assign a value of type '%s' to a place of type '%s'", type_str(et),
                          type_str(lt));
        }
    } else if (nr != nl) {
        cerr_node(LAT(lhs, 0), 526, "assignment mismatch: %lu places but %lu values", (unsigned long)nl, (unsigned long)nr);
    } else {
        for (i = 0; i < nl; i++) {
            U32 lt = ck.scratch[mark + i], r = LAT(rhs, i);
            if (lt) {
                expr_to(r, lt, "assignment");
            } else {
                U32 t = expr_value(r, 0);
                if (type_contains_type(t))
                    cerr_node(r, 485, "a value of type '%s' cannot be used at run time", type_str(t));
            }
        }
    }
    ck.nscratch = mark;
}

static void check_op_assign(U32 n)
{
    Place pl;
    int op = ND(n).op, bop, k;
    U32 lt, rt;
    lt = check_place(ND(n).a, &pl, 1, "assign to");
    write_place(ND(n).a, &pl);
    bop = op - T_PLUS_ASSIGN;
    {
        static const int base_ops[] = {
            T_PLUS, T_MINUS, T_STAR, T_SLASH, T_PERCENT, T_PLUSPCT, T_MINUSPCT, T_STARPCT,
            T_AMP, T_PIPE, T_CARET, T_SHL, T_SHR
        };
        bop = base_ops[bop];
    }
    k = TKIND(type_base(lt));
    if (bop == T_SHL || bop == T_SHR) {
        rt = expr_value(ND(n).b, 0);
        if (k != TY_INT)
            cerr_node(n, 446, "operator '%s' is not defined on '%s'", tok_names[op], type_str(lt));
        if (!type_is_integer(rt))
            cerr_node(n, 446, "shift count must be an integer, not '%s'", type_str(rt));
        return;
    }
    expr_to(ND(n).b, lt, "compound assignment");
    if (bop == T_PLUS || bop == T_MINUS || bop == T_STAR || bop == T_SLASH) {
        if (k != TY_INT && k != TY_FLOAT)
            cerr_node(n, 446, "operator '%s' is not defined on '%s'", tok_names[op], type_str(lt));
    } else if (k != TY_INT) {
        cerr_node(n, 446, "operator '%s' is not defined on '%s'", tok_names[op], type_str(lt));
    }
}

static void check_var(U32 n)
{
    U32 name = TOKNAME(ND(n).a), t = eval_type(ND(n).b), s;
    runtime_var_type(t, ND(n).b, name);
    if (ND(n).c) {
        expr_to(ND(n).c, t, "the initialiser");
    } else if (!zeroable(t, ND(n).b)) {
        cerr_node(ND(n).b, 330, "variable '%s' needs an initial value: '%s' has no zero value", nm(name), type_str(t));
    }
    s = sym_new(SK_VAR, name, ND(n).a, n, t);
    declare_local(s);
    ANN_REF(n) = s;
}

/* ---- control flow ---- */

static U32 bind_cond(U32 c)
{
    U32 t = expr_value(ND(c).b, 0), s;
    if (TKIND(t) != TY_OPT)
        cerr_node(ND(c).b, 504, "'%s := e' needs an optional value, not '%s'", nm(TOKNAME(ND(c).a)), type_str(t));
    s = sym_new(SK_BIND, TOKNAME(ND(c).a), ND(c).a, c, TYPE(t)->a);
    declare_local(s);
    ANN_REF(c) = s;
    ann_set(c, TYPE(t)->a, 0);
    return s;
}

static void bool_cond(U32 c, const char *what)
{
    U32 t = expr_value(c, TID_BOOL);
    if (TKIND(type_base(t)) != TY_BOOL)
        cerr_node(c, 503, "the condition of '%s' must be 'bool', not '%s'", what, type_str(t));
}

static int check_if(U32 n)
{
    U32 cond = ND(n).a, mark = scope_mark();
    int t1, t2 = 0;
    if (ND(cond).kind == N_COND_BIND)
        bind_cond(cond);
    else
        bool_cond(cond, "if");
    t1 = check_block(ND(n).b);
    scope_pop(mark);
    if (ND(n).c)
        t2 = ND(ND(n).c).kind == N_IF ? check_if(ND(n).c) : check_block(ND(n).c);
    return ND(n).c && t1 && t2;
}

static void push_loop(U32 node, U32 label_tok)
{
    U32 label = label_tok ? TOKNAME(label_tok) : 0, i;
    if (label) {
        for (i = ck.fn->loop_base; i < ck.nloops; i++)
            if (ck.loops[i].label == label)
                cerr_tok(label_tok, 507, "label '%s' is already used by an enclosing loop", nm(label));
    }
    if (ck.nloops == ck.caploops)
        ck.loops = (Loop *)grow_array(ck.loops, &ck.caploops, ck.nloops + 1, sizeof(Loop));
    ck.loops[ck.nloops].node = node;
    ck.loops[ck.nloops].label = label;
    ck.loops[ck.nloops].broken = 0;
    ck.nloops++;
}

static int check_while(U32 n)
{
    U32 cond = ND(n).a, mark = scope_mark(), c;
    int broken;
    push_loop(n, ND(n).c);
    if (ND(cond).kind == N_COND_BIND)
        bind_cond(cond);
    else
        bool_cond(cond, "while");
    check_block(ND(n).b);
    scope_pop(mark);
    broken = ck.loops[--ck.nloops].broken;
    if (broken)
        ANN_CONV(n) = LOOP_BROKEN;
    c = strip_paren(cond);
    return ND(c).kind == N_TRUE && !broken;
}

static int check_for(U32 n)
{
    U32 rec = ND(n).a, t1 = XL(rec), t2 = XL(rec + 1), e = XL(rec + 2), hi = XL(rec + 3);
    U32 mark = scope_mark(), xt, it = TID_I64, s;
    int ref = (ND(n).flags & FOR_REF) != 0, kind;
    if (hi) {
        U32 ta, tb;
        if (ref)
            cerr_node(e, 522, "'for &x' needs an array, slice or pointer to an array, not a range");
        if (t2)
            cerr_tok(t2, 523, "a range loop has only one binding");
        if (is_untyped_lit(e) && !is_untyped_lit(hi)) {
            tb = expr_value(hi, 0);
            ta = expr_value(e, tb);
        } else {
            ta = expr_value(e, 0);
            tb = expr_value(hi, ta);
        }
        if (ta != tb)
            cerr_node(hi, 524, "mismatched range bound types '%s' and '%s'", type_str(ta), type_str(tb));
        if (!type_is_integer(ta))
            cerr_node(e, 524, "range bounds must be integers, not '%s'", type_str(ta));
        xt = ta;
        kind = RK_FOR_RANGE;
    } else {
        U32 t = expr_value(e, 0), b = type_base(t);
        switch (TKIND(b)) {
        case TY_ARRAY:
            xt = TYPE(b)->a;
            kind = RK_FOR_ARRAY;
            if (ref) {
                Place pl;
                if (!place_of_checked(e, &pl))
                    cerr_node(e, 522, "'for &x' over an array needs an array place (a variable), not a temporary value");
                if (pl.root && pl.local_rooted)
                    prog.syms[pl.root].flags |= SF_BOXED;
            }
            break;
        case TY_SLICE:
            xt = TYPE(b)->a;
            kind = RK_FOR_SLICE;
            break;
        case TY_STRING:
            if (ref)
                cerr_node(e, 522, "cannot take references to the characters of a string");
            xt = TID_RUNE;
            kind = RK_FOR_STRING;
            break;
        case TY_PTR:
            if (TKIND(type_base(TYPE(b)->a)) == TY_ARRAY) {
                xt = TYPE(type_base(TYPE(b)->a))->a;
                kind = RK_FOR_PTR_ARRAY;
                break;
            }
            /* fall through */
        default:
            cerr_node(e, 521, "cannot iterate over a value of type '%s'", type_str(t));
            return 0;
        }
        if (ref)
            xt = type_ptr(xt);
    }
    ANN_KIND(n) = (U8)kind;
    s = sym_new(SK_BIND, TOKNAME(t1), t1, n, xt);
    ANN_REF(n) = s;
    if (t2)
        sym_new(SK_BIND, TOKNAME(t2), t2, n, it);
    declare_local(s);
    if (t2)
        declare_local(s + 1);
    push_loop(n, ND(n).c);
    check_block(ND(n).b);
    if (ck.loops[--ck.nloops].broken)
        ANN_CONV(n) = LOOP_BROKEN;
    scope_pop(mark);
    return 0;
}

static void check_jump(U32 n)
{
    int is_break = ND(n).kind == N_BREAK;
    const char *what = is_break ? "break" : "continue";
    U32 label = ND(n).a ? TOKNAME(ND(n).a) : 0, i;
    if (!ck.fn)
        cerr_node(n, 505, "'%s' outside a loop", what);
    for (i = ck.nloops; i > ck.fn->loop_base; i--) {
        Loop *l = &ck.loops[i - 1];
        if (!l->node)
            cerr_node(n, 508, "'%s' cannot leave a 'defer' body", what);
        if (!label || l->label == label) {
            if (is_break)
                l->broken = 1;
            ANN_REF(n) = l->node;
            return;
        }
    }
    if (label)
        cerr_tok(ND(n).a, 506, "there is no enclosing loop labelled '%s'", nm(label));
    cerr_node(n, 505, "'%s' outside a loop", what);
}

static int is_ok_lit(U32 e)
{
    e = strip_paren(e);
    return ND(e).kind == N_IDENT && ANN_REF(e) && (prog.syms[ANN_REF(e)].flags & SF_UNIVERSE) &&
           prog.syms[ANN_REF(e)].type == TID_ERROR;
}

/* err.detail.forward: `return f(...)` passes f's detail on when the detail
 * types are identical; either may be NoDetail (E0512 otherwise). */
static void check_forward(U32 e)
{
    U32 mine = fn_detail(ck.fn->type), theirs = fn_detail(call_fn_type(e)), nd;
    if (!mine || !theirs || mine == theirs)
        return;
    nd = nodetail_type(e);
    if (mine != nd && theirs != nd)
        cerr_node(e, 512, "the call's detail type '%s' differs from the function's detail type '%s'", type_str(theirs),
                  type_str(mine));
}

static void check_return(U32 n)
{
    U32 exprs = ND(n).a, ne = LLEN(exprs), rl = TYPE(ck.fn->type)->b, nres = LIST_LEN(rl), i;
    int has_blank = 0, last_err;
    if (ck.fn->defer_depth > 0)
        cerr_node(n, 510, "'return' is not allowed in a 'defer' body");
    if (nres == 0) {
        if (ne > 0)
            cerr_node(n, 511, "this function has no results, so 'return' takes no values");
        return;
    }
    if (ne == 0)
        cerr_node(n, 511, "missing return value%s (the function returns %lu value%s)", nres == 1 ? "" : "s",
                  (unsigned long)nres, nres == 1 ? "" : "s");
    last_err = LIST_AT(rl, nres - 1) == TID_ERROR;
    if (ne == 1 && nres > 1) {
        U32 e = LAT(exprs, 0), t;
        if (ND(strip_paren(e)).kind != N_CALL)
            cerr_node(n, 511, "wrong number of return values (expected %lu, found 1)", (unsigned long)nres);
        t = expr(e, 0);
        if (TKIND(t) != TY_TUPLE || LIST_LEN(TYPE(t)->a) != nres)
            cerr_node(n, 511, "wrong number of return values (expected %lu, the call produces %lu)", (unsigned long)nres,
                      (unsigned long)(TKIND(t) == TY_TUPLE ? LIST_LEN(TYPE(t)->a) : t == TID_VOID ? 0 : 1));
        for (i = 0; i < nres; i++)
            if (LIST_AT(TYPE(t)->a, i) != LIST_AT(rl, i))
                cerr_node(e, 512, "the call returns '%s' but the function returns '%s'", type_str(t),
                          type_str(type_tuple(&tt.lists[rl + 1], nres)));
        if (last_err)
            check_forward(e);
        return;
    }
    if (ne != nres && !(last_err && ne == nres + 1))
        cerr_node(n, 511, "wrong number of return values (expected %lu, found %lu)", (unsigned long)nres, (unsigned long)ne);
    for (i = 0; i < nres; i++) {
        U32 e = LAT(exprs, i), rt = LIST_AT(rl, i);
        if (is_blank(e)) {
            if (!last_err)
                cerr_node(e, 613, "'_' can only be returned when the function's last result is an 'Error'");
            if (i == nres - 1)
                cerr_node(e, 613, "'_' cannot be returned in place of the 'Error' result");
            ann_set(e, rt, 0);
            ANN_CONV(e) = CONV_POISON;
            has_blank = 1;
            continue;
        }
        expr_to(e, rt, "the return value");
        if (nres == 1 && ne == 1 && last_err && ND(strip_paren(e)).kind == N_CALL)
            check_forward(e);
    }
    if (has_blank && is_ok_lit(LAT(exprs, nres - 1)))
        cerr_node(LAT(exprs, nres - 1), 614, "a 'return' with '_' cannot return 'ok' ('_' stands for a value on the error path)");
    if (ne == nres + 1) {
        /* err.detail.return: the detail operand */
        U32 e = LAT(exprs, nres);
        if (is_ok_lit(LAT(exprs, nres - 1)))
            cerr_node(LAT(exprs, nres - 1), 617, "a 'return' with a detail cannot return 'ok' (the detail describes a failure)");
        if (is_blank(e))
            cerr_node(e, 613, "'_' cannot be returned as the detail (leave the detail out instead)");
        expr_to(e, fn_detail(ck.fn->type), "the detail");
    }
}

static int check_defer(U32 n)
{
    push_loop(0, 0);
    ck.fn->defer_depth++;
    stmt(ND(n).a);
    ck.fn->defer_depth--;
    ck.nloops--;
    return 0;
}

static void check_assert(U32 n)
{
    U32 t;
    ck.pure = PURE_ASSERT;
    t = expr_value(ND(n).a, TID_BOOL);
    if (TKIND(type_base(t)) != TY_BOOL)
        cerr_node(ND(n).a, 609, "an assert condition must be 'bool', not '%s'", type_str(t));
    if (ND(n).b)
        check_format(ND(n).b, ND(n).c, (ND(n).flags & ASSERT_AUDIT) ? "audit" : "assert");
    ck.pure = PURE_NONE;
}

/* instr.zone.name, instr.count.name: a comptime-known non-empty string */
static void check_instr_name(U32 e)
{
    U32 t = expr_value(e, TID_STRING), v;
    if (TKIND(type_base(t)) != TY_STRING)
        cerr_node(e, 450, "the name of a zone or counter must be a 'string', not '%s'", type_str(t));
    v = ANN_VAL(e);
    if (!v || VAL_IS_TYPE(v) || VAL(v)->kind != VK_STRING)
        cerr_node(e, 530, "the name of a zone or counter must be known at compile time");
    if (vt.strs[VAL(v)->u.r.a].len == 0)
        cerr_node(e, 531, "the name of a zone or counter cannot be empty");
}

static int check_zone(U32 n)
{
    check_instr_name(ND(n).a);
    return check_block(ND(n).b);
}

static void check_counter(U32 n)
{
    check_instr_name(ND(n).a);
    if (ND(n).b) {
        /* instr.count.value: an 'int', pure (like an assert condition) */
        ck.pure = PURE_ASSERT;
        expr_to(ND(n).b, TID_I64, "the amount of '#count'");
        ck.pure = PURE_NONE;
    }
}

static int check_expr_stmt(U32 n)
{
    U32 call = ND(n).a, t = expr(call, 0);
    if (has_error(t))
        cerr_node(call, 501, "the 'Error' result of this call is ignored (check it, or discard it with '_ = ...')");
    return ANN_KIND(call) == RK_CALL_BUILTIN && ANN_REF(call) == BI_PANIC;
}

/* ---- switch (spec 8.7) ---- */

static int check_switch(U32 n)
{
    U32 subj = ND(n).a, clauses = ND(n).b, nc = LLEN(clauses), t, b, i, j, mark = ck.nscratch;
    U32 covered = 0, total = 0;
    int kind, term_all = 1, has_else = 0;
    t = expr_value(subj, 0);
    b = type_base(t);
    if (TKIND(b) == TY_UNION) {
        kind = RK_SWITCH_UNION;
    } else if (TKIND(b) == TY_PTR && TKIND(type_base(TYPE(b)->a)) == TY_UNION) {
        kind = RK_SWITCH_UNION_PTR;
        b = type_base(TYPE(b)->a);
        t = TYPE(type_base(t))->a;
    } else if (TKIND(b) == TY_ANY) {
        kind = RK_SWITCH_ANY;
    } else if (TKIND(b) == TY_INT || TKIND(b) == TY_RUNE || TKIND(b) == TY_BOOL || TKIND(b) == TY_ENUM ||
               TKIND(b) == TY_ERROR) {
        kind = RK_SWITCH_VALUE;
    } else if (TKIND(b) == TY_STRING) {
        cerr_node(n, 1, "'switch' on strings is not supported in v0");
        return 0;
    } else {
        cerr_node(subj, 514, "cannot switch on a value of type '%s'", type_str(t));
        return 0;
    }
    ANN_KIND(n) = (U8)kind;
    if (kind == RK_SWITCH_UNION || kind == RK_SWITCH_UNION_PTR) {
        require_complete(b, subj);
        total = TYPE(b)->b;
    } else if (TKIND(b) == TY_ENUM) {
        require_complete(b, subj);
        total = TYPE(b)->b;
    } else if (TKIND(b) == TY_BOOL) {
        total = 2;
    }
    for (i = 0; i < nc; i++) {
        U32 c = LAT(clauses, i), exprs = ND(c).a, ne = LLEN(exprs), smark = scope_mark(), saved_block = block_mark;
        int term;
        if (ND(c).flags & CASE_ELSE) {
            if (has_else)
                cerr_node(c, 517, "a switch can have only one 'else' clause");
            has_else = 1;
        }
        for (j = 0; j < ne; j++) {
            U32 e = LAT(exprs, j), k;
            if (kind == RK_SWITCH_VALUE) {
                U32 v;
                int saved = ck.const_ctx;
                ck.const_ctx = (int)e;
                expr_to(e, t, "a case value");
                ck.const_ctx = saved;
                v = ANN_VAL(e);
                if (!v)
                    v = ct_value(e, t);
                if (!v || VAL_IS_TYPE(v))
                    cerr_node(e, 486, "a case value must be known at compile time");
                for (k = mark; k < ck.nscratch; k++) {
                    Val *p = VAL(ck.scratch[k]), *q = VAL(v);
                    if ((q->kind == VK_ERROR && p->u.r.a == q->u.r.a) ||
                        (q->kind != VK_ERROR && u64_eq(p->u.i, q->u.i)))
                        cerr_node(e, 515, "duplicate case value");
                }
                push_scratch(v);
                covered++;
            } else if (kind == RK_SWITCH_ANY) {
                U32 ce = strip_paren(e), ty, bindn = 0;
                if (ND(ce).kind == N_CALL && LLEN(ND(ce).b) == 1 && ND(LAT(ND(ce).b, 0)).kind == N_IDENT) {
                    int saved = ck.const_ctx;
                    U32 ct;
                    ck.const_ctx = (int)ND(ce).a;
                    ct = expr_value(ND(ce).a, 0);
                    ck.const_ctx = saved;
                    if (ct == TID_TYPE && VAL_IS_TYPE(ANN_VAL(ND(ce).a))) {
                        ty = VAL_TYPE_OF(ANN_VAL(ND(ce).a));
                        bindn = LAT(ND(ce).b, 0);
                    } else {
                        ty = eval_type(e);
                    }
                } else {
                    ty = eval_type(e);
                }
                if (type_contains_type(ty))
                    cerr_node(e, 520, "'%s' values never occur at run time", type_str(ty));
                for (k = mark; k < ck.nscratch; k++)
                    if (ck.scratch[k] == ty)
                        cerr_node(e, 515, "type '%s' appears in more than one case", type_str(ty));
                push_scratch(ty);
                type_mark_id(ty);
                ann_set(e, TID_TYPE, VAL_OF_TYPE(ty));
                if (bindn) {
                    U32 s;
                    if (ne != 1)
                        cerr_node(e, 520, "a case with several types cannot bind a value");
                    ann_set(ND(ce).a, TID_TYPE, VAL_OF_TYPE(ty));
                    s = sym_new(SK_BIND, TOKNAME(ND(bindn).tok), ND(bindn).tok, bindn, ty);
                    declare_local(s);
                    ANN_REF(bindn) = s;
                    ann_set(bindn, ty, 0);
                }
            } else {
                /* union cases: .v, .v(name) */
                U32 ce = strip_paren(e), sel = ce, bindn = 0, f, vi, name;
                if (ND(ce).kind == N_CALL) {
                    if (LLEN(ND(ce).b) != 1 || ND(LAT(ND(ce).b, 0)).kind != N_IDENT)
                        cerr_node(e, 519, "a union case binding must be a single name: '.variant(name)'");
                    sel = strip_paren(ND(ce).a);
                    bindn = LAT(ND(ce).b, 0);
                }
                if (ND(sel).kind != N_IMPLICIT_SEL)
                    cerr_node(e, 519, "a union case must be '.variant' or '.variant(name)'");
                name = TOKNAME(ND(sel).a);
                f = find_field(b, name);
                if (f == U32_MAX)
                    cerr_tok(ND(sel).a, 453, "'%s' has no variant named '%s'", type_str(t), nm(name));
                vi = f - TYPE(b)->a;
                for (k = mark; k < ck.nscratch; k++)
                    if (ck.scratch[k] == vi)
                        cerr_node(e, 515, "variant '%s' appears in more than one case", nm(name));
                push_scratch(vi);
                covered++;
                ANN_KIND(sel) = RK_VARIANT;
                ANN_REF(sel) = vi;
                ann_set(sel, t, 0);
                if (bindn) {
                    U32 pt = tt.fields[f].type, s;
                    if (!pt)
                        cerr_node(e, 519, "variant '%s' has no payload to bind", nm(name));
                    if (ne != 1)
                        cerr_node(e, 519, "a case with several variants cannot bind a payload");
                    s = sym_new(SK_BIND, TOKNAME(ND(bindn).tok), ND(bindn).tok, bindn, pt);
                    declare_local(s);
                    ANN_REF(bindn) = s;
                    ann_set(bindn, pt, 0);
                    ann_set(ce, pt, 0);
                }
            }
        }
        block_mark = scope_mark();
        term = check_stmt_list(ND(c).b);
        block_mark = saved_block;
        scope_pop(smark);
        if (!term)
            term_all = 0;
    }
    ck.nscratch = mark;
    if (!has_else) {
        if (total == 0)
            cerr_node(n, 516, "a switch on '%s' must have an 'else' clause", type_str(t));
        if (covered < total) {
            /* name the first missing member/variant */
            if (TKIND(b) == TY_BOOL)
                cerr_node(n, 516, "switch on 'bool' does not cover both values (add the missing case or an 'else' clause)");
            for (i = 0; i < total; i++) {
                U32 f = TYPE(b)->a + i, k, found = 0;
                for (k = 0; k < nc && !found; k++) {
                    U32 ex = ND(LAT(clauses, k)).a, q;
                    for (q = 0; q < LLEN(ex); q++) {
                        U32 e = strip_paren(LAT(ex, q));
                        if (TKIND(b) == TY_ENUM) {
                            U32 v = ANN_VAL(e);
                            if (v && u64_eq(VAL(v)->u.i, tt.fields[f].val))
                                found = 1;
                        } else {
                            U32 sel = ND(e).kind == N_CALL ? strip_paren(ND(e).a) : e;
                            if (ANN_REF(sel) == i)
                                found = 1;
                        }
                    }
                }
                if (!found)
                    cerr_node(n, 516, "switch on '%s' does not cover %s '%s' (add the case or an 'else' clause)",
                              type_str(t), TKIND(b) == TY_ENUM ? "member" : "variant", nm(tt.fields[f].name));
            }
        }
    }
    return term_all && nc > 0;
}

/* ---- dispatch ---- */

static int stmt(U32 n)
{
    switch (ND(n).kind) {
    case N_BLOCK:
        return check_block(n);
    case N_EXPR_STMT:
        return check_expr_stmt(n);
    case N_DEFINE:
        check_define(n);
        return 0;
    case N_ASSIGN:
        check_assign(n);
        return 0;
    case N_OP_ASSIGN:
        check_op_assign(n);
        return 0;
    case N_VAR:
        check_var(n);
        return 0;
    case N_CONST:
        check_local_const(n);
        return 0;
    case N_IF:
        return check_if(n);
    case N_WHILE:
        return check_while(n);
    case N_FOR:
        return check_for(n);
    case N_SWITCH:
        return check_switch(n);
    case N_RETURN:
        check_return(n);
        return 1;
    case N_BREAK: case N_CONTINUE:
        check_jump(n);
        return 0;
    case N_DEFER:
        return check_defer(n);
    case N_UNSAFE: {
        int t;
        ck.fn->unsafe_depth++;
        mark_impure(IMP_UNSAFE_BLOCK, n, 0);
        t = check_block(ND(n).a);
        ck.fn->unsafe_depth--;
        return t;
    }
    case N_ASSERT:
        check_assert(n);
        return 0;
    case N_ZONE:
        return check_zone(n);
    case N_COUNTER:
        check_counter(n);
        return 0;
    case N_PARALLEL:
        cerr_node(n, 1, "'parallel for' is not supported in v0");
        return 0;
    case N_TASKS:
        cerr_node(n, 1, "'parallel' task blocks are not supported in v0");
        return 0;
    case N_UNCHECKED:
        cerr_node(n, 1, "'#unchecked' is not supported in v0");
        return 0;
    case N_INSERT:
        cerr_node(n, 1, "'#insert' is not supported in v0");
        return 0;
    default:
        cerr_node(n, 1, "unexpected statement");
        return 0;
    }
}
