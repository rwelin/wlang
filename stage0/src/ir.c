/* ir.c - the IR module: tables, layout helpers, static data, constant
 * blobs (zero, poison and compile-time values), and the readable dump. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "ir.h"
#include "check.h"

IrModule irm;

const char *const ir_op_names[] = {
    "nop", "const", "blob", "str", "zero", "func", "mov",
    "add", "sub", "mul", "div", "rem", "neg", "addw", "subw", "mulw",
    "and", "or", "xor", "shl", "shr", "not", "lnot", "abs", "min", "max",
    "addc", "subc", "mulc",
    "eq", "ne", "lt", "le", "gt", "ge",
    "cast", "trunc", "bitcast",
    "extract", "insert", "extracti", "inserti",
    "chkgen", "load", "store", "refoff", "refidx", "subslice", "frameref", "mkany",
    "chkbounds", "chkslice", "chkstrb", "chk", "chktid", "trap",
    "call", "calli", "callf", "intrin",
    "frame_enter", "frame_exit",
    "jmp", "br", "switch", "ret", "unreachable"
};

const char *const ir_intrin_names[] = {
    "none",
    "raw.offset", "raw.diff", "raw.load", "raw.store", "raw.copy",
    "raw.fill", "raw.init_header", "raw.header_gen", "raw.header_flags",
    "raw.header_size", "raw.bump_gen", "raw.make_ptr", "raw.make_slice",
    "raw.make_string", "raw.block_of", "raw.slice_block", "raw.string_block",
    "type_name", "error_name", "error_message", "utf8_decode", "fmt_f64"
};

const char *const ir_site_names[] = {
    "", "call", "assert", "assert", "requires", "ensures", "panic", "bounds",
    "string boundary", "stale", "placeholder", "overflow", "division", "shift",
    "cast", "unwrap", "any type", "exit code"
};

/* ---- type helpers ---- */

int ir_class(U32 t)
{
    switch (TKIND(type_base(t))) {
    case TY_BOOL: case TY_INT: case TY_RUNE: case TY_ERROR: case TY_RAWPTR:
    case TY_FN: case TY_TYPE: case TY_ENUM:
        return RC_INT;
    case TY_FLOAT:
        return RC_FLOAT;
    default:
        return RC_AGG;
    }
}

int ir_int_bits(U32 t)
{
    U32 b = type_base(t);
    switch (TKIND(b)) {
    case TY_BOOL: return 8;
    case TY_INT: return TYPE(b)->bits;
    case TY_ENUM: return TYPE(TYPE(b)->c)->bits;
    case TY_RAWPTR: case TY_FN: return 64;
    case TY_FLOAT: return TYPE(b)->bits;
    default: return 32;     /* rune, Error, type */
    }
}

int ir_int_signed(U32 t)
{
    U32 b = type_base(t);
    if (TKIND(b) == TY_INT)
        return (TYPE(b)->flags & TFL_SIGNED) != 0;
    if (TKIND(b) == TY_ENUM)
        return (TYPE(TYPE(b)->c)->flags & TFL_SIGNED) != 0;
    return 0;
}

U32 ir_size(U32 t)
{
    if (t == TID_TYPE)
        return 4;
    if (!(TYPE(t)->flags & TFL_LAYOUT))
        type_layout(t, 0);
    return (U32)u64_to_ul(TYPE(t)->size);
}

U32 ir_align(U32 t)
{
    if (t == TID_TYPE)
        return 4;
    if (!(TYPE(t)->flags & TFL_LAYOUT))
        type_layout(t, 0);
    return TYPE(t)->align ? TYPE(t)->align : 1;
}

int ir_opt_niche(U32 opt)
{
    U32 b;
    ir_size(opt);
    if (!(TYPE(opt)->flags & TFL_NICHE))
        return 0;
    b = type_base(TYPE(opt)->a);
    return (TKIND(b) == TY_SLICE || TKIND(b) == TY_STRING) ? 2 : 1;
}

U32 ir_union_payload_off(U32 u)
{
    U32 b = type_base(u), i, maxal = 1, tagsize;
    Type *ty = TYPE(b);
    tagsize = ty->b <= 256 ? 1 : 2;
    for (i = 0; i < ty->b; i++) {
        U32 pt = tt.fields[ty->a + i].type;
        if (pt && ir_align(pt) > maxal)
            maxal = ir_align(pt);
    }
    return (tagsize + maxal - 1) / maxal * maxal;
}

/* ---- growable arrays ---- */

#define GROW(arr, n, cap, need, T) \
    do { if ((need) > (cap)) (arr) = (T *)grow_array((arr), &(cap), (need), sizeof(T)); } while (0)

/* ---- static data ---- */

static U32 str_hash(const char *p, U32 len)
{
    U32 h = 2166136261UL, i;
    for (i = 0; i < len; i++)
        h = ((h ^ (U8)p[i]) * 16777619UL) & 0xFFFFFFFFUL;
    return h;
}

/* strtab entries: data offset + 1 (0 = empty); the length is stored in the
 * 4 bytes before the string's bytes? No: we keep a parallel length table. */
static U32 *strtab_len;

static void strtab_grow(void)
{
    U32 newcap = irm.strmask ? (irm.strmask + 1) * 2 : 1024, i;
    U32 *nt = (U32 *)xmalloc(newcap * sizeof(U32)), *nl = (U32 *)xmalloc(newcap * sizeof(U32));
    memset(nt, 0, newcap * sizeof(U32));
    memset(nl, 0, newcap * sizeof(U32));
    for (i = 0; irm.strmask && i <= irm.strmask; i++) {
        if (irm.strtab[i]) {
            U32 off = irm.strtab[i] - 1, len = strtab_len[i];
            U32 h = str_hash((const char *)irm.data + off, len) & (newcap - 1);
            while (nt[h])
                h = (h + 1) & (newcap - 1);
            nt[h] = irm.strtab[i];
            nl[h] = len;
        }
    }
    free(irm.strtab);
    free(strtab_len);
    irm.strtab = nt;
    strtab_len = nl;
    irm.strmask = newcap - 1;
}

U32 ir_data_str(const char *p, U32 len)
{
    U32 h, off;
    if (len == 0)
        return 0;
    if ((irm.strcount + 1) * 2 > irm.strmask + 1 || !irm.strmask)
        strtab_grow();
    h = str_hash(p, len) & irm.strmask;
    while (irm.strtab[h]) {
        off = irm.strtab[h] - 1;
        if (strtab_len[h] == len && memcmp(irm.data + off, p, len) == 0)
            return off;
        h = (h + 1) & irm.strmask;
    }
    GROW(irm.data, irm.ndata, irm.capdata, irm.ndata + len + 8, U8);
    off = irm.ndata;
    memcpy(irm.data + off, p, len);
    irm.ndata += len;
    /* keep every string start 8-aligned: cheap, and helps backends */
    while (irm.ndata & 7)
        irm.data[irm.ndata++] = 0;
    irm.strtab[h] = off + 1;
    strtab_len[h] = len;
    irm.strcount++;
    return off;
}

/* ---- blobs ---- */

static U8 *bt;          /* blob under construction */
static U32 nbt, capbt;
static IrReloc *brel;
static U32 nbrel, capbrel;
static int host_le = -1;

static void bt_reserve(U32 size)
{
    GROW(bt, nbt, capbt, size, U8);
    memset(bt, 0, size);
    nbt = size;
    nbrel = 0;
}

static void put_le(U8 *p, U64 v, U32 n)
{
    U32 i;
    unsigned long lo = v.lo, hi = v.hi;
    for (i = 0; i < n; i++) {
        if (i < 4)
            p[i] = (U8)((lo >> (8 * i)) & 0xFF);
        else
            p[i] = (U8)((hi >> (8 * (i - 4))) & 0xFF);
    }
}

static void check_host(void)
{
    if (host_le < 0) {
        union { U32 x; U8 b[sizeof(U32)]; } u;
        u.x = 1;
        host_le = u.b[0] == 1;
    }
}

static void put_float(U8 *p, double d, int bits)
{
    U8 tmp[8];
    U32 i, n = bits == 32 ? 4 : 8;
    check_host();
    if (bits == 32) {
        float f = (float)d;
        memcpy(tmp, &f, 4);
    } else {
        memcpy(tmp, &d, 8);
    }
    for (i = 0; i < n; i++)
        p[i] = host_le ? tmp[i] : tmp[n - 1 - i];
}

static void add_reloc(U32 at, U32 kind, U32 target, U32 len)
{
    GROW(brel, nbrel, capbrel, nbrel + 1, IrReloc);
    brel[nbrel].at = at;
    brel[nbrel].kind = kind;
    brel[nbrel].target = target;
    brel[nbrel].len = len;
    nbrel++;
}

static U32 commit_blob(U32 type)
{
    IrBlob *b;
    GROW(irm.blobs, irm.nblobs, irm.capblobs, irm.nblobs + 1, IrBlob);
    GROW(irm.blobdata, irm.nblobdata, irm.capblobdata, irm.nblobdata + nbt + 8, U8);
    GROW(irm.relocs, irm.nrelocs, irm.caprelocs, irm.nrelocs + nbrel + 1, IrReloc);
    b = &irm.blobs[irm.nblobs];
    b->type = type;
    b->off = irm.nblobdata;
    b->size = nbt;
    b->reloc0 = irm.nrelocs;
    b->nrelocs = nbrel;
    memcpy(irm.blobdata + irm.nblobdata, bt, nbt);
    irm.nblobdata += nbt;
    while (irm.nblobdata & 7)
        irm.blobdata[irm.nblobdata++] = 0;
    if (nbrel)
        memcpy(irm.relocs + irm.nrelocs, brel, nbrel * sizeof(IrReloc));
    irm.nrelocs += nbrel;
    return irm.nblobs++;
}

static U8 *zmemo;       /* per type: 0 unknown, 1 zero is all bytes, 2 not */
static U32 nzmemo;

int ir_zero_is_bytes(U32 t)
{
    U32 b, i;
    int r = 1;
    if (t < nzmemo && zmemo[t])
        return zmemo[t] == 1;
    b = type_base(t);
    switch (TKIND(b)) {
    case TY_OPT:
        r = ir_opt_niche(b) != 2;
        break;
    case TY_ARRAY:
        r = u64_is_zero(TYPE(b)->len) || ir_zero_is_bytes(TYPE(b)->a);
        break;
    case TY_STRUCT:
        for (i = 0; i < TYPE(b)->b && r; i++)
            r = ir_zero_is_bytes(tt.fields[TYPE(b)->a + i].type);
        break;
    case TY_UNION:
        if (TYPE(b)->b && tt.fields[TYPE(b)->a].type)
            r = ir_zero_is_bytes(tt.fields[TYPE(b)->a].type);
        break;
    default:
        break;
    }
    if (t >= nzmemo) {
        U32 old = nzmemo, n = tt.n + 64;
        zmemo = (U8 *)xrealloc(zmemo, n);
        memset(zmemo + old, 0, n - old);
        nzmemo = n;
    }
    zmemo[t] = (U8)(r ? 1 : 2);
    return r;
}

/* Fixes the niche `none`s inside a zero value at off. */
static void zero_fix(U32 t, U32 off)
{
    U32 b = type_base(t), i;
    if (ir_zero_is_bytes(t))
        return;
    switch (TKIND(b)) {
    case TY_OPT:
        memset(bt + off + REF_LEN, 0xFF, 8);
        break;
    case TY_ARRAY: {
        U32 n = (U32)u64_to_ul(TYPE(b)->len), es = ir_size(TYPE(b)->a);
        for (i = 0; i < n; i++)
            zero_fix(TYPE(b)->a, off + i * es);
        break;
    }
    case TY_STRUCT:
        for (i = 0; i < TYPE(b)->b; i++) {
            Field *f = &tt.fields[TYPE(b)->a + i];
            zero_fix(f->type, off + (U32)u64_to_ul(f->val));
        }
        break;
    case TY_UNION:
        zero_fix(tt.fields[TYPE(b)->a].type, off + ir_union_payload_off(b));
        break;
    default:
        break;
    }
}

static U32 *zblob, *pblob;  /* per type: blob index + 1 */
static U32 nzblob, npblob;

static U32 *memo_slot(U32 **arr, U32 *n, U32 t)
{
    if (t >= *n) {
        U32 old = *n, nn = tt.n + 64;
        *arr = (U32 *)xrealloc(*arr, nn * sizeof(U32));
        memset(*arr + old, 0, (nn - old) * sizeof(U32));
        *n = nn;
    }
    return &(*arr)[t];
}

U32 ir_zero_blob(U32 t)
{
    U32 *slot = memo_slot(&zblob, &nzblob, t);
    if (*slot)
        return *slot - 1;
    bt_reserve(ir_size(t));
    zero_fix(t, 0);
    *slot = commit_blob(t) + 1;
    return *slot - 1;
}

static void poison_at(U32 t, U32 off)
{
    U32 b = type_base(t), i;
    if (TYPE(b)->flags & TFL_ZEROABLE) {
        zero_fix(t, off);
        return;
    }
    switch (TKIND(b)) {
    case TY_PTR:
        add_reloc(off, RELOC_POISON_PTR, 0, 0);
        break;
    case TY_ANY:
        add_reloc(off, RELOC_POISON_PTR, 0, 0);
        break;
    case TY_FN:
        add_reloc(off, RELOC_POISON_FN, 0, 0);
        break;
    case TY_ENUM:
        put_le(bt + off, tt.fields[TYPE(b)->a].val, ir_size(b));
        break;
    case TY_ARRAY: {
        U32 n = (U32)u64_to_ul(TYPE(b)->len), es = ir_size(TYPE(b)->a);
        for (i = 0; i < n; i++)
            poison_at(TYPE(b)->a, off + i * es);
        break;
    }
    case TY_STRUCT:
        for (i = 0; i < TYPE(b)->b; i++) {
            Field *f = &tt.fields[TYPE(b)->a + i];
            poison_at(f->type, off + (U32)u64_to_ul(f->val));
        }
        break;
    case TY_UNION:
        if (tt.fields[TYPE(b)->a].type)
            poison_at(tt.fields[TYPE(b)->a].type, off + ir_union_payload_off(b));
        break;
    default:
        break;
    }
}

U32 ir_poison_blob(U32 t)
{
    U32 *slot = memo_slot(&pblob, &npblob, t);
    if (*slot)
        return *slot - 1;
    bt_reserve(ir_size(t));
    poison_at(t, 0);
    *slot = commit_blob(t) + 1;
    return *slot - 1;
}

/* Writes compile-time value v of type t at off. */
static void val_at(U32 t, U32 v, U32 off)
{
    Val *x;
    U32 b = type_base(t), i;
    if (!v || VAL_IS_TYPE(v)) {
        if (VAL_IS_TYPE(v))
            put_le(bt + off, u64_from_ul((unsigned long)VAL_TYPE_OF(v)), 4);
        return;
    }
    x = VAL(v);
    switch (x->kind) {
    case VK_INT: case VK_BOOL:
        put_le(bt + off, x->u.i, ir_size(t));
        break;
    case VK_FLOAT:
        put_float(bt + off, x->u.f, TYPE(b)->bits);
        break;
    case VK_ERROR:
        put_le(bt + off, u64_from_ul((unsigned long)error_id(x->u.r.a)), 4);
        break;
    case VK_STRING: {
        Str s = vt.strs[x->u.r.a];
        add_reloc(off, RELOC_STR, ir_data_str(s.p, s.len), s.len);
        put_le(bt + off + REF_LEN, u64_from_ul((unsigned long)s.len), 8);
        break;
    }
    case VK_FN:
        add_reloc(off, RELOC_FN, ir_func_of(x->u.r.a), 0);
        break;
    case VK_NULL: case VK_ZERO:
        zero_fix(t, off);
        break;
    case VK_SOME: {
        U32 pt = TYPE(b)->a;
        val_at(pt, x->u.r.a, off);
        if (!ir_opt_niche(b))
            bt[off + ir_size(pt)] = 1;
        break;
    }
    case VK_AGG:
        if (TKIND(b) == TY_STRUCT) {
            for (i = 0; i < x->u.r.b; i++) {
                Field *f = &tt.fields[TYPE(b)->a + i];
                val_at(f->type, vt.list[x->u.r.a + i], off + (U32)u64_to_ul(f->val));
            }
        } else {
            U32 es = ir_size(TYPE(b)->a);
            for (i = 0; i < x->u.r.b; i++)
                val_at(TYPE(b)->a, vt.list[x->u.r.a + i], off + i * es);
        }
        break;
    case VK_UNION: {
        U32 vi = x->u.r.a, pt = tt.fields[TYPE(b)->a + vi].type;
        put_le(bt + off, u64_from_ul((unsigned long)vi), TYPE(b)->b <= 256 ? 1 : 2);
        if (pt) {
            if (x->u.r.b)
                val_at(pt, x->u.r.b, off + ir_union_payload_off(b));
            else
                zero_fix(pt, off + ir_union_payload_off(b));
        }
        break;
    }
    default:
        break;
    }
}

U32 ir_val_blob(U32 t, U32 v);
U32 ir_val_blob(U32 t, U32 v)
{
    bt_reserve(ir_size(t));
    if (!ir_zero_is_bytes(t))
        zero_fix(t, 0);
    val_at(t, v, 0);
    return commit_blob(t);
}

/* ---- functions ---- */

static void func_name(U32 func, Buf *out)
{
    Func *fu = &prog.funcs[func];
    if (fu->flags & FN_F_TEST) {
        File *f = prog.files[fu->file];
        Str s = f->strs[f->ast.nodes[f->ast.nodes[fu->node].a].a];
        buf_puts(out, "test \"");
        buf_putn(out, s.p, s.len);
        buf_putc(out, '"');
        return;
    }
    if (fu->flags & FN_F_INST) {
        inst_name(fu->inst, out);
        return;
    }
    if (fu->sym && (prog.syms[fu->sym].flags & SF_GLOBAL)) {
        sym_canonical(fu->sym, out);
        return;
    }
    if (fu->parent)
        func_name(fu->parent, out);
    else
        buf_puts(out, module_display(fu->module));
    buf_putc(out, '.');
    if (fu->sym) {
        buf_puts(out, intern_str(&prog.ctx.names, prog.syms[fu->sym].name).p);
    } else {
        File *f = prog.files[fu->file];
        U32 line, col;
        file_linecol(f, f->toks[f->ast.nodes[fu->node].tok].off, &line, &col);
        buf_puts(out, "fn@");
        buf_putul(out, (unsigned long)line);
        buf_putc(out, ':');
        buf_putul(out, (unsigned long)col);
    }
}

U32 ir_new_func(U32 func, U32 type, const char *name, U32 nlen);
U32 ir_new_func(U32 func, U32 type, const char *name, U32 nlen)
{
    IrFunc *f;
    GROW(irm.funcs, irm.nfuncs, irm.capfuncs, irm.nfuncs + 1, IrFunc);
    f = &irm.funcs[irm.nfuncs];
    memset(f, 0, sizeof *f);
    f->func = func;
    f->type = type;
    f->flags = IRF_CREATED;
    f->name = ir_data_str(name, nlen);
    f->name_len = nlen;
    f->nres = type ? LIST_LEN(TYPE(type)->b) : 0;
    return irm.nfuncs++;
}

U32 ir_func_of(U32 func)
{
    U32 r;
    Buf b;
    if (func >= irm.cap_func_ir) {
        U32 old = irm.cap_func_ir;
        irm.func_ir = (U32 *)grow_array(irm.func_ir, &irm.cap_func_ir, func + 1, sizeof(U32));
        memset(irm.func_ir + old, 0, (irm.cap_func_ir - old) * sizeof(U32));
    }
    if (irm.func_ir[func])
        return irm.func_ir[func];
    b.p = 0;
    b.n = b.cap = 0;
    func_name(func, &b);
    r = ir_new_func(func, prog.funcs[func].type, b.p, b.n);
    if (prog.funcs[func].flags & FN_F_TEST)
        irm.funcs[r].flags |= IRF_TEST;
    buf_free(&b);
    irm.func_ir[func] = r;
    return r;
}

void ir_init(int audits)
{
    U32 i;
    memset(&irm, 0, sizeof irm);
    irm.audits = audits;
    /* index 0 of every table is "none" */
    irm.funcs = (IrFunc *)grow_array(0, &irm.capfuncs, 64, sizeof(IrFunc));
    memset(&irm.funcs[0], 0, sizeof(IrFunc));
    irm.nfuncs = 1;
    irm.lists = (U32 *)grow_array(0, &irm.caplists, 1024, sizeof(U32));
    irm.lists[0] = 0;
    irm.nlists = 1;
    irm.consts = (U64 *)grow_array(0, &irm.capconsts, 64, sizeof(U64));
    irm.consts[0] = U64_ZERO;
    irm.nconsts = 1;
    irm.sites = (IrSite *)grow_array(0, &irm.capsites, 256, sizeof(IrSite));
    memset(&irm.sites[0], 0, sizeof(IrSite));
    irm.nsites = 1;
    irm.data = (U8 *)grow_array(0, &irm.capdata, 4096, 1);
    memset(irm.data, 0, 8);
    irm.ndata = 8;      /* offset 0 = the empty string */
    irm.blobs = (IrBlob *)grow_array(0, &irm.capblobs, 64, sizeof(IrBlob));
    memset(&irm.blobs[0], 0, sizeof(IrBlob));
    irm.nblobs = 1;
    /* error tables: id 0 = ok */
    irm.nerr = prog.nerrors + 1;
    irm.err_name = (U32 *)xmalloc(irm.nerr * 4 * sizeof(U32));
    irm.err_name_len = irm.err_name + irm.nerr;
    irm.err_msg = irm.err_name + 2 * irm.nerr;
    irm.err_msg_len = irm.err_name + 3 * irm.nerr;
    irm.err_name[0] = ir_data_str("ok", 2);
    irm.err_name_len[0] = 2;
    irm.err_msg[0] = ir_data_str("no error", 8);
    irm.err_msg_len[0] = 8;
    for (i = 0; i < prog.nerrors; i++) {
        U32 s = prog.error_syms[i];
        Sym *sy = &prog.syms[s];
        File *f = prog.files[sy->file];
        Str m = f->strs[f->ast.nodes[f->ast.nodes[sy->node].c].a];
        Buf b;
        b.p = 0;
        b.n = b.cap = 0;
        sym_canonical(s, &b);
        irm.err_name[i + 1] = ir_data_str(b.p, b.n);
        irm.err_name_len[i + 1] = b.n;
        irm.err_msg[i + 1] = ir_data_str(m.p, m.len);
        irm.err_msg_len[i + 1] = m.len;
        buf_free(&b);
    }
    /* type names by type id */
    irm.ntid = 1;
    if (irm.ct)
        return;
    for (i = 1; i < tt.n; i++)
        if (TYPE(i)->typeid >= irm.ntid)
            irm.ntid = TYPE(i)->typeid + 1;
    irm.tname = (U32 *)xmalloc(irm.ntid * 2 * sizeof(U32));
    irm.tname_len = irm.tname + irm.ntid;
    memset(irm.tname, 0, irm.ntid * 2 * sizeof(U32));
    for (i = 1; i < tt.n; i++) {
        U32 id = TYPE(i)->typeid;
        if (id) {
            const char *s = type_str(i);
            irm.tname[id] = ir_data_str(s, (U32)strlen(s));
            irm.tname_len[id] = (U32)strlen(s);
        }
    }
}

void ir_init_ct(void)
{
    ir_init(1);
    irm.ct = 1;
}

void ir_forget_funcs(U32 from)
{
    U32 i;
    for (i = from; i < irm.cap_func_ir; i++)
        if (irm.func_ir[i] && (i >= prog.nfuncs || !(prog.funcs[i].flags & FN_F_INST))) {
            irm.funcs[irm.func_ir[i]].func = 0;
            irm.func_ir[i] = 0;
        }
}

void ir_free(void)
{
    free(irm.funcs);
    free(irm.ins);
    free(irm.blocks);
    free(irm.regs);
    free(irm.lists);
    free(irm.consts);
    free(irm.sites);
    free(irm.data);
    free(irm.blobdata);
    free(irm.blobs);
    free(irm.relocs);
    free(irm.func_ir);
    free(irm.strtab);
    free(irm.err_name);
    free(irm.tname);
    free(strtab_len);
    free(bt);
    free(brel);
    free(zmemo);
    free(zblob);
    free(pblob);
    strtab_len = 0;
    bt = 0;
    brel = 0;
    zmemo = 0;
    zblob = pblob = 0;
    nbt = capbt = nbrel = capbrel = nzmemo = nzblob = npblob = 0;
    memset(&irm, 0, sizeof irm);
}

/* ---- dump ---- */

static void put_reg(Buf *out, U32 r)
{
    buf_putc(out, '%');
    buf_putul(out, (unsigned long)r);
}

static void put_list(Buf *out, U32 l)
{
    U32 i;
    buf_putc(out, '(');
    for (i = 0; l && i < IR_LIST_LEN(l); i++) {
        if (i)
            buf_puts(out, ", ");
        put_reg(out, IR_LIST_AT(l, i));
    }
    buf_putc(out, ')');
}

static void put_data_str(Buf *out, U32 off, U32 len)
{
    U32 i;
    buf_putc(out, '"');
    for (i = 0; i < len; i++) {
        U8 c = irm.data[off + i];
        if (c == '"' || c == '\\') {
            buf_putc(out, '\\');
            buf_putc(out, c);
        } else if (c == '\n') {
            buf_puts(out, "\\n");
        } else if (c < 0x20 || c >= 0x7F) {
            char b[8];
            sprintf(b, "\\x%02x", c);
            buf_puts(out, b);
        } else {
            buf_putc(out, c);
        }
    }
    buf_putc(out, '"');
}

static void put_const(Buf *out, U32 type, U64 v)
{
    char num[40];
    if (ir_class(type) == RC_FLOAT) {
        double d;
        U8 b[8];
        U32 i;
        check_host();
        for (i = 0; i < 8; i++) {
            unsigned long w = i < 4 ? v.lo : v.hi;
            U8 x = (U8)((w >> (8 * (i & 3))) & 0xFF);
            b[host_le ? i : 7 - i] = x;
        }
        memcpy(&d, b, 8);
        sprintf(num, "%.17g", d);
        buf_puts(out, num);
        return;
    }
    if (ir_int_signed(type))
        i64_to_dec(v, num);
    else
        u64_to_dec(v, num);
    buf_puts(out, num);
}

static void put_site(Buf *out, U32 s)
{
    IrSite *si = &irm.sites[s];
    U32 line, col;
    if (!s)
        return;
    file_linecol(prog.files[si->file], si->off, &line, &col);
    buf_puts(out, "  !");
    buf_puts(out, ir_site_names[si->kind]);
    buf_putc(out, ' ');
    buf_putul(out, (unsigned long)line);
    buf_putc(out, ':');
    buf_putul(out, (unsigned long)col);
    if (si->cond_len) {
        buf_puts(out, " ");
        put_data_str(out, si->cond, si->cond_len);
    }
}

static void dump_ins(Buf *out, U32 f, IrIns *in)
{
    int op = in->op;
    buf_puts(out, "    ");
    switch (op) {
    case IR_STORE: case IR_CHKGEN: case IR_CHKBOUNDS: case IR_CHKSLICE: case IR_CHKSTRB:
    case IR_CHK: case IR_CHKTID: case IR_TRAP: case IR_FRAME_ENTER: case IR_FRAME_EXIT:
    case IR_JMP: case IR_BR: case IR_SWITCH: case IR_RET: case IR_UNREACHABLE: case IR_INSERT:
    case IR_INSERTI: case IR_CALL: case IR_CALLI: case IR_CALLF: case IR_INTRIN:
        break;
    default:
        put_reg(out, in->dst);
        buf_putc(out, ' ');
        buf_puts(out, type_str(IR_REGTYPE(f, in->dst)));
        buf_puts(out, " = ");
    }
    if (op == IR_CALL || op == IR_CALLI || op == IR_CALLF || op == IR_INTRIN) {
        if (in->dst && IR_LIST_LEN(in->dst)) {
            put_list(out, in->dst);
            buf_puts(out, " = ");
        }
    }
    buf_puts(out, ir_op_names[op]);
    switch (op) {
    case IR_CONST:
        buf_putc(out, ' ');
        put_const(out, IR_REGTYPE(f, in->dst), irm.consts[in->a]);
        break;
    case IR_BLOB: {
        IrBlob *b = &irm.blobs[in->a];
        U32 i;
        buf_puts(out, " [");
        for (i = 0; i < b->size && i < 64; i++) {
            char hx[4];
            sprintf(hx, "%02x", irm.blobdata[b->off + i]);
            buf_puts(out, hx);
        }
        if (b->size > 64)
            buf_puts(out, "...");
        buf_putc(out, ']');
        for (i = 0; i < b->nrelocs; i++) {
            IrReloc *r = &irm.relocs[b->reloc0 + i];
            buf_puts(out, " @");
            buf_putul(out, (unsigned long)r->at);
            switch (r->kind) {
            case RELOC_STR:
                buf_putc(out, '=');
                put_data_str(out, r->target, r->len);
                break;
            case RELOC_FN:
                buf_puts(out, "=fn ");
                buf_putn(out, (const char *)irm.data + irm.funcs[r->target].name, irm.funcs[r->target].name_len);
                break;
            case RELOC_POISON_PTR:
                buf_puts(out, "=poison");
                break;
            default:
                buf_puts(out, "=poison_fn");
            }
        }
        break;
    }
    case IR_STR:
        buf_putc(out, ' ');
        put_data_str(out, in->a, in->b);
        break;
    case IR_FUNC:
        buf_putc(out, ' ');
        buf_putn(out, (const char *)irm.data + irm.funcs[in->a].name, irm.funcs[in->a].name_len);
        break;
    case IR_ZERO: case IR_FRAME_EXIT: case IR_UNREACHABLE:
        break;
    case IR_MOV: case IR_NEG: case IR_NOT: case IR_LNOT: case IR_ABS: case IR_CAST:
    case IR_TRUNC: case IR_BITCAST: case IR_CHK: case IR_CHKGEN:
        buf_putc(out, ' ');
        put_reg(out, in->a);
        break;
    case IR_ADDC: case IR_SUBC: case IR_MULC:
        buf_putc(out, ' ');
        put_reg(out, in->a);
        buf_puts(out, ", ");
        put_reg(out, in->b);
        buf_puts(out, " -> ");
        put_reg(out, in->c);
        break;
    case IR_EXTRACT: case IR_LOAD: case IR_REFOFF:
        buf_putc(out, ' ');
        put_reg(out, in->a);
        buf_puts(out, " +");
        buf_putul(out, (unsigned long)in->b);
        break;
    case IR_INSERT:
        buf_putc(out, ' ');
        put_reg(out, in->dst);
        buf_puts(out, " +");
        buf_putul(out, (unsigned long)in->b);
        buf_puts(out, " <- ");
        put_reg(out, in->a);
        break;
    case IR_INSERTI:
        buf_putc(out, ' ');
        put_reg(out, in->dst);
        buf_putc(out, '[');
        put_reg(out, in->b);
        buf_puts(out, "] <- ");
        put_reg(out, in->a);
        break;
    case IR_STORE:
        buf_putc(out, ' ');
        buf_puts(out, type_str(in->type));
        buf_putc(out, ' ');
        put_reg(out, in->a);
        buf_puts(out, " +");
        buf_putul(out, (unsigned long)in->b);
        buf_puts(out, " <- ");
        if (in->c)
            put_reg(out, in->c);
        else
            buf_puts(out, "zero");
        break;
    case IR_FRAMEREF: case IR_FRAME_ENTER:
        buf_puts(out, " +");
        buf_putul(out, (unsigned long)in->a);
        break;
    case IR_MKANY: case IR_CHKTID:
        buf_putc(out, ' ');
        put_reg(out, in->a);
        buf_puts(out, ", tid ");
        buf_putul(out, (unsigned long)in->b);
        break;
    case IR_TRAP:
        buf_putc(out, ' ');
        put_list(out, in->a);
        break;
    case IR_CALL:
        buf_putc(out, ' ');
        buf_putn(out, (const char *)irm.data + irm.funcs[in->a].name, irm.funcs[in->a].name_len);
        put_list(out, in->b);
        break;
    case IR_CALLI:
        buf_putc(out, ' ');
        put_reg(out, in->a);
        put_list(out, in->b);
        break;
    case IR_CALLF:
        buf_putc(out, ' ');
        buf_putn(out, (const char *)irm.data + in->a, in->c);
        put_list(out, in->b);
        break;
    case IR_INTRIN:
        buf_putc(out, ' ');
        buf_puts(out, ir_intrin_names[in->a]);
        if (in->type) {
            buf_putc(out, '[');
            buf_puts(out, type_str(in->type));
            buf_putc(out, ']');
        }
        put_list(out, in->b);
        break;
    case IR_JMP:
        buf_puts(out, " b");
        buf_putul(out, (unsigned long)in->a);
        break;
    case IR_BR:
        buf_putc(out, ' ');
        put_reg(out, in->a);
        buf_puts(out, ", b");
        buf_putul(out, (unsigned long)in->b);
        buf_puts(out, ", b");
        buf_putul(out, (unsigned long)in->c);
        break;
    case IR_SWITCH: {
        U32 i, l = in->b;
        buf_putc(out, ' ');
        put_reg(out, in->a);
        buf_puts(out, " [");
        for (i = 0; i < IR_LIST_LEN(l); i += 2) {
            if (i)
                buf_puts(out, ", ");
            put_const(out, TID_I64, irm.consts[IR_LIST_AT(l, i)]);
            buf_puts(out, ": b");
            buf_putul(out, (unsigned long)IR_LIST_AT(l, i + 1));
        }
        buf_puts(out, "] else b");
        buf_putul(out, (unsigned long)in->c);
        break;
    }
    case IR_RET:
        buf_putc(out, ' ');
        put_list(out, in->a);
        break;
    default:
        /* binary forms */
        buf_putc(out, ' ');
        put_reg(out, in->a);
        buf_puts(out, ", ");
        put_reg(out, in->b);
        if (op == IR_CHKSLICE || op == IR_SUBSLICE) {
            buf_puts(out, ", ");
            put_reg(out, in->c);
        }
        if (op == IR_STORE || (op >= IR_EQ && op <= IR_GE)) {
            buf_puts(out, " : ");
            buf_puts(out, type_str(in->type));
        }
    }
    put_site(out, in->site);
    buf_putc(out, '\n');
}

void ir_dump_func(Buf *out, U32 f)
{
    IrFunc *fn = &irm.funcs[f];
    U32 b, i;
    buf_puts(out, "func ");
    buf_putn(out, (const char *)irm.data + fn->name, fn->name_len);
    buf_puts(out, " : ");
    buf_puts(out, fn->type ? type_str(fn->type) : "thunk");
    buf_putc(out, '\n');
    if (fn->nregs) {
        buf_puts(out, "  params ");
        buf_putul(out, (unsigned long)fn->nparams);
        buf_puts(out, ", regs ");
        buf_putul(out, (unsigned long)fn->nregs);
        if (fn->flags & IRF_FRAME) {
            buf_puts(out, ", box ");
            buf_putul(out, (unsigned long)fn->box_size);
        }
        buf_putc(out, '\n');
    }
    for (b = 0; b < fn->nblocks; b++) {
        IrBlock *bl = &irm.blocks[fn->block0 + b];
        buf_puts(out, "  b");
        buf_putul(out, (unsigned long)b);
        buf_puts(out, ":\n");
        for (i = 0; i < bl->n; i++)
            dump_ins(out, f, &irm.ins[bl->first + i]);
    }
    buf_putc(out, '\n');
}
