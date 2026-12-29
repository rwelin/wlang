/* dump.c - `w dump-types`: a stable, readable listing of every declaration's
 * type and value and of every named type's layout (golden tests). */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "checkint.h"
#include "fltfmt.h"

/* The bytes of a string or rune literal between quotes q
 * (type.name.ct_value): \\, the quote, LF, CR and tab escaped, other
 * control bytes as \\xHH, everything else verbatim. */
static void put_quoted(Buf *out, const char *p, U32 n, int q)
{
    U32 i;
    buf_putc(out, q);
    for (i = 0; i < n; i++) {
        unsigned char c = (unsigned char)p[i];
        if (c == q || c == '\\') {
            buf_putc(out, '\\');
            buf_putc(out, c);
        } else if (c == '\n') {
            buf_puts(out, "\\n");
        } else if (c == '\r') {
            buf_puts(out, "\\r");
        } else if (c == '\t') {
            buf_puts(out, "\\t");
        } else if (c < 0x20 || c == 0x7F) {
            char b[8];
            sprintf(b, "\\x%02x", c);
            buf_puts(out, b);
        } else {
            buf_putc(out, c);
        }
    }
    buf_putc(out, q);
}

static void put_str(Buf *out, Str s)
{
    put_quoted(out, s.p, s.len, '"');
}

static void put_rune(Buf *out, unsigned long r)
{
    char u[4];
    U32 n;
    if (r < 0x80) {
        u[0] = (char)r;
        n = 1;
    } else if (r < 0x800) {
        u[0] = (char)(0xC0 | (r >> 6));
        u[1] = (char)(0x80 | (r & 0x3F));
        n = 2;
    } else if (r < 0x10000) {
        u[0] = (char)(0xE0 | (r >> 12));
        u[1] = (char)(0x80 | ((r >> 6) & 0x3F));
        u[2] = (char)(0x80 | (r & 0x3F));
        n = 3;
    } else {
        u[0] = (char)(0xF0 | (r >> 18));
        u[1] = (char)(0x80 | ((r >> 12) & 0x3F));
        u[2] = (char)(0x80 | ((r >> 6) & 0x3F));
        u[3] = (char)(0x80 | (r & 0x3F));
        n = 4;
    }
    put_quoted(out, u, n, '\'');
}

static void put_u64(Buf *out, U64 v, int sgn)
{
    char num[32];
    if (sgn)
        i64_to_dec(v, num);
    else
        u64_to_dec(v, num);
    buf_puts(out, num);
}

static void put_val(Buf *out, U32 v);

void dump_val(Buf *out, U32 v)
{
    put_val(out, v);
}

/* type.name.canonical: values as instantiation arguments (enum values as
 * Type.member, floats in the trap float format). */
static int canon_mode;

void canon_val(Buf *out, U32 v)
{
    canon_mode = 1;
    put_val(out, v);
    canon_mode = 0;
}

/* The zero value of type t in canonical form (type.name.ct_value). */
static void put_zero(Buf *out, U32 t)
{
    U32 b = type_base(t), i;
    Type *ty = TYPE(b);
    switch (ty->kind) {
    case TY_BOOL:
        buf_puts(out, "false");
        return;
    case TY_FLOAT:
        buf_puts(out, "0.0");
        return;
    case TY_RUNE:
        put_rune(out, 0);
        return;
    case TY_STRING:
        buf_puts(out, "\"\"");
        return;
    case TY_ERROR:
        buf_puts(out, "ok");
        return;
    case TY_OPT:
        buf_puts(out, "none");
        return;
    case TY_ENUM:
        type_print(t, out);
        for (i = 0; i < ty->b; i++)
            if (u64_is_zero(tt.fields[ty->a + i].val)) {
                buf_putc(out, '.');
                buf_puts(out, nm(tt.fields[ty->a + i].name));
            }
        return;
    case TY_STRUCT:
    case TY_ARRAY: {
        U32 n = ty->kind == TY_STRUCT ? ty->b : (U32)u64_to_ul(ty->len);
        type_print(t, out);
        buf_puts(out, ".{");
        for (i = 0; i < n; i++) {
            if (i)
                buf_puts(out, ", ");
            if (ty->kind == TY_STRUCT) {
                buf_puts(out, nm(tt.fields[ty->a + i].name));
                buf_puts(out, " = ");
                put_zero(out, tt.fields[ty->a + i].type);
            } else
                put_zero(out, ty->a);
            ty = TYPE(b);
        }
        buf_putc(out, '}');
        return;
    }
    case TY_UNION:
        type_print(t, out);
        buf_putc(out, '.');
        buf_puts(out, nm(tt.fields[ty->a].name));
        if (tt.fields[ty->a].type) {
            buf_putc(out, '(');
            put_zero(out, tt.fields[ty->a].type);
            buf_putc(out, ')');
        }
        return;
    default:
        buf_putc(out, '0');
    }
}

static void put_val(Buf *out, U32 v)
{
    Val *x;
    U32 b, i;
    char num[64];
    if (!v) {
        buf_puts(out, "?");
        return;
    }
    if (VAL_IS_TYPE(v)) {
        type_print(VAL_TYPE_OF(v), out);
        return;
    }
    x = VAL(v);
    b = type_base(x->type);
    switch (x->kind) {
    case VK_INT:
        if (TKIND(b) == TY_ENUM) {
            for (i = 0; i < TYPE(b)->b; i++)
                if (u64_eq(tt.fields[TYPE(b)->a + i].val, x->u.i)) {
                    if (canon_mode)
                        type_print(x->type, out);
                    buf_putc(out, '.');
                    buf_puts(out, nm(tt.fields[TYPE(b)->a + i].name));
                    return;
                }
            put_u64(out, x->u.i, type_is_signed(TYPE(b)->c));
        } else if (TKIND(b) == TY_RUNE && canon_mode) {
            put_rune(out, u64_to_ul(x->u.i));
        } else if (TKIND(b) == TY_RUNE) {
            sprintf(num, "U+%04lX", u64_to_ul(x->u.i));
            buf_puts(out, num);
        } else {
            put_u64(out, x->u.i, TKIND(b) == TY_INT && type_is_signed(b));
        }
        return;
    case VK_FLOAT:
        if (canon_mode) {
            flt_format(num, x->u.f, TYPE(b)->bits == 32 ? 32 : 64);
            buf_puts(out, num);
            return;
        }
        sprintf(num, "%.17g", x->u.f);
        buf_puts(out, num);
        if (!strchr(num, '.') && !strchr(num, 'e') && !strchr(num, 'n') && !strchr(num, 'i'))
            buf_puts(out, ".0");
        return;
    case VK_BOOL:
        buf_puts(out, u64_is_zero(x->u.i) ? "false" : "true");
        return;
    case VK_STRING:
        put_str(out, vt.strs[x->u.r.a]);
        return;
    case VK_ERROR:
        if (x->u.r.a)
            sym_canonical(x->u.r.a, out);
        else
            buf_puts(out, "ok");
        return;
    case VK_FN: {
        Func *fu = &prog.funcs[x->u.r.a];
        if (canon_mode) {
            func_display(x->u.r.a, out);
            return;
        }
        buf_puts(out, "fn ");
        if (fu->sym)
            sym_canonical(fu->sym, out);
        else
            buf_puts(out, "<literal>");
        return;
    }
    case VK_FOREIGN:
        buf_puts(out, "#foreign ");
        put_str(out, vt.strs[x->u.r.a]);
        return;
    case VK_NULL:
        buf_puts(out, "none");
        return;
    case VK_SOME:
        put_val(out, x->u.r.a);
        return;
    case VK_AGG:
        if (canon_mode) {
            type_print(x->type, out);
            buf_putc(out, '.');
        }
        buf_putc(out, '{');
        for (i = 0; i < x->u.r.b; i++) {
            if (i)
                buf_puts(out, ", ");
            if (TKIND(b) == TY_STRUCT) {
                buf_puts(out, nm(tt.fields[TYPE(b)->a + i].name));
                buf_puts(out, " = ");
            }
            put_val(out, vt.list[x->u.r.a + i]);
        }
        buf_putc(out, '}');
        return;
    case VK_UNION:
        if (canon_mode)
            type_print(x->type, out);
        buf_putc(out, '.');
        buf_puts(out, nm(tt.fields[TYPE(b)->a + x->u.r.a].name));
        if (x->u.r.b) {
            buf_putc(out, '(');
            put_val(out, x->u.r.b);
            buf_putc(out, ')');
        }
        return;
    case VK_ZERO:
        if (canon_mode) {
            put_zero(out, x->type);
            return;
        }
        buf_puts(out, TKIND(b) == TY_OPT ? "none" : "{}");
        return;
    default:
        buf_puts(out, "?");
    }
}

static void put_layout(Buf *out, U32 t)
{
    Type *ty = TYPE(t);
    char num[32];
    if (!(ty->flags & TFL_LAYOUT)) {
        U32 blk;
        if (type_layout(t, &blk) != LAY_OK)
            return;
    }
    ty = TYPE(t);
    u64_to_dec(ty->size, num);
    buf_puts(out, " size ");
    buf_puts(out, num);
    buf_puts(out, " align ");
    buf_putul(out, (unsigned long)ty->align);
    buf_puts(out, (ty->flags & TFL_ZEROABLE) ? " zeroable" : " nonzeroable");
}

static int cmp_mod(const void *a, const void *b)
{
    U32 x = *(const U32 *)a, y = *(const U32 *)b;
    return strcmp(prog.mods[x].path, prog.mods[y].path);
}

static int shown(U32 m, int all)
{
    return all || !prog.mods[m].is_std || m == 0;
}

static void dump_type_def(Buf *out, U32 t)
{
    Type *ty = TYPE(t);
    U32 i;
    buf_puts(out, "  ");
    type_print(t, out);
    switch (ty->kind) {
    case TY_STRUCT: buf_puts(out, " struct"); break;
    case TY_UNION: buf_puts(out, " union"); break;
    case TY_ENUM: buf_puts(out, " enum "); type_print(ty->c, out); break;
    default: buf_puts(out, " distinct "); type_print(ty->a, out); break;
    }
    put_layout(out, t);
    ty = TYPE(t);
    if (ty->kind == TY_UNION && (ty->flags & TFL_LAYOUT)) {
        U32 maxal = 1, tagsize = ty->c == TID_U8 ? 1 : 2, off;
        for (i = 0; i < ty->b; i++) {
            U32 pt = tt.fields[ty->a + i].type;
            if (pt && TYPE(pt)->align > maxal)
                maxal = TYPE(pt)->align;
        }
        off = (tagsize + maxal - 1) / maxal * maxal;
        buf_puts(out, " tag ");
        type_print(ty->c, out);
        buf_puts(out, " payload @");
        buf_putul(out, (unsigned long)off);
    }
    buf_putc(out, '\n');
    if (ty->kind == TY_DISTINCT)
        return;
    for (i = 0; i < ty->b; i++) {
        Field *f = &tt.fields[ty->a + i];
        buf_puts(out, "    ");
        if (ty->kind == TY_STRUCT && f->pub)
            buf_puts(out, "pub ");
        buf_puts(out, nm(f->name));
        if (ty->kind == TY_STRUCT) {
            buf_puts(out, ": ");
            type_print(f->type, out);
            if (ty->flags & TFL_LAYOUT) {
                char num[32];
                u64_to_dec(f->val, num);
                buf_puts(out, " @");
                buf_puts(out, num);
            }
        } else if (ty->kind == TY_UNION) {
            if (f->type) {
                buf_puts(out, ": ");
                type_print(f->type, out);
            }
        } else {
            buf_puts(out, " = ");
            put_u64(out, f->val, type_is_signed(ty->c));
        }
        buf_putc(out, '\n');
    }
}

void dump_types(Buf *out, int all)
{
    U32 *order = (U32 *)xmalloc((prog.nmods + 1) * sizeof(U32)), i, k, t;
    for (i = 0; i < prog.nmods; i++)
        order[i] = i;
    qsort(order, prog.nmods, sizeof(U32), cmp_mod);
    for (k = 0; k < prog.nmods; k++) {
        U32 m = order[k], fi;
        if (!shown(m, all))
            continue;
        buf_puts(out, "module ");
        buf_puts(out, module_display(m));
        buf_putc(out, '\n');
        for (fi = prog.mods[m].first_file; fi < prog.mods[m].first_file + prog.mods[m].nfiles; fi++) {
            File *f = prog.files[fi];
            U32 decls = f->ast.nodes[f->ast.root].a, j;
            for (j = 0; j < AST_LIST_LEN(&f->ast, decls); j++) {
                U32 d = AST_LIST_AT(&f->ast, decls, j), s;
                Node *nd = &f->ast.nodes[d];
                if (nd->kind == N_TEST) {
                    buf_puts(out, "  test ");
                    put_str(out, f->strs[f->ast.nodes[nd->a].a]);
                    buf_putc(out, '\n');
                    continue;
                }
                if (nd->kind != N_CONST)
                    continue;
                s = f->ann_ref ? f->ann_ref[d] : 0;
                if (!s)
                    continue;
                buf_puts(out, "  ");
                if (prog.syms[s].flags & SF_PUB)
                    buf_puts(out, "pub ");
                buf_puts(out, nm(prog.syms[s].name));
                buf_puts(out, " : ");
                if (prog.syms[s].kind == SK_IMPORT) {
                    buf_puts(out, "module ");
                    buf_puts(out, prog.syms[s].state == SS_DONE ? module_display(prog.syms[s].val) : "?");
                } else if (prog.syms[s].state != SS_DONE) {
                    buf_puts(out, "<error>");
                } else if (prog.syms[s].flags & SF_GENERIC) {
                    buf_puts(out, "<generic function>");
                } else if (prog.syms[s].flags & SF_TYPEFN) {
                    buf_puts(out, "<type function>");
                } else {
                    U32 v = prog.syms[s].val;
                    type_print(prog.syms[s].type, out);
                    if (v && !(!VAL_IS_TYPE(v) && VAL(v)->kind == VK_FN)) {
                        buf_puts(out, " = ");
                        put_val(out, v);
                        if (VAL_IS_TYPE(v) && !type_contains_type(VAL_TYPE_OF(v)))
                            put_layout(out, VAL_TYPE_OF(v));
                    }
                }
                buf_putc(out, '\n');
            }
        }
    }
    buf_puts(out, "types\n");
    for (t = TID_FIRST_FREE; t < tt.n; t++) {
        Type *ty = TYPE(t);
        if (!type_is_nominal(t) || !(ty->flags & TFL_COMPLETE) || !ty->file)
            continue;
        if (!shown(ty->module, all))
            continue;
        dump_type_def(out, t);
    }
    if (prog.nerrors) {
        int any = 0;
        for (i = 0; i < prog.nerrors; i++) {
            U32 s = prog.error_syms[i];
            File *f;
            if (!shown(prog.syms[s].module, all))
                continue;
            if (!any)
                buf_puts(out, "errors\n");
            any = 1;
            f = prog.files[prog.syms[s].file];
            buf_puts(out, "  ");
            buf_putul(out, (unsigned long)i + 1);
            buf_putc(out, ' ');
            sym_canonical(s, out);
            buf_putc(out, ' ');
            put_str(out, f->strs[f->ast.nodes[f->ast.nodes[prog.syms[s].node].c].a]);
            buf_putc(out, '\n');
        }
    }
    free(order);
}
