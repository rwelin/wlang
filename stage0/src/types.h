/* types.h - the type table (spec 5, layouts per spec 14).
 *
 * Every type is a 32-bit index into one flat global table `tt.types`.
 * Structural types (*T, []T, [N]T, ?T, function types, result tuples) are
 * hash-consed: building the same structure twice yields the same index, so
 * type identity (spec 5.20) is index equality.  Nominal types (struct, enum,
 * union, distinct) are created once per type expression node (memoised by
 * (file, node), so re-running a suspended checker job finds the same type)
 * and are identical only to themselves.
 *
 * Fixed indices: TID_INVALID (0, "error, already reported"), TID_VOID (the
 * "type" of a call without results; not a W type), the primitive types, and
 * TID_TYPEKIND (the universe enum TypeKind).
 *
 * Kind-specific fields:
 *   TY_INT       bits = width, TFL_SIGNED
 *   TY_FLOAT     bits = 32 / 64
 *   TY_PTR, TY_SLICE, TY_OPT   a = element type
 *   TY_ARRAY     a = element type, len = N
 *   TY_FN        a = parameter list (tt.lists), b = result list;
 *                c = detail type of an error function (spec 10.5), 0 for
 *                NoDetail; TFL_UNSAFE, TFL_VARIADIC (the last parameter is
 *                ..T and its list entry is T)
 *   TY_TUPLE     a = list of the result types of a multi-result call
 *   TY_STRUCT    a = first field (tt.fields), b = field count
 *   TY_UNION     a = first variant (tt.fields; Field.type = payload or 0),
 *                b = variant count, c = tag type (TID_U8 / TID_U16)
 *   TY_ENUM      a = first member (tt.fields; Field.val = value bits),
 *                b = member count, c = backing integer type
 *   TY_DISTINCT  a = base type
 * Lists in tt.lists: lists[L] = count, the items follow.
 *
 * Nominal types start incomplete (no fields yet); TFL_COMPLETE is set once
 * their members are known.  Layout (size, align, offsets, zeroability) is
 * computed on demand by
 * type_layout and cached.
 */
#ifndef W_TYPES_H
#define W_TYPES_H

#include "base.h"
#include "u64.h"

enum TypeKind {
    TY_INVALID, TY_VOID,
    TY_BOOL, TY_INT, TY_FLOAT, TY_RUNE, TY_STRING, TY_ERROR, TY_ANY,
    TY_RAWPTR, TY_TYPE,
    TY_PTR, TY_SLICE, TY_ARRAY, TY_OPT, TY_FN, TY_TUPLE,
    TY_STRUCT, TY_ENUM, TY_UNION, TY_DISTINCT,
    TY_COUNT
};

/* Type.flags */
#define TFL_SIGNED     0x0001
#define TFL_UNSAFE     0x0002
#define TFL_VARIADIC   0x0004
#define TFL_COMPLETE   0x0008   /* nominal: members known */
#define TFL_LAYOUT     0x0010   /* size/align/zeroable/ccompat computed */
#define TFL_LAYING     0x0020   /* layout in progress (cycle detection) */
#define TFL_ZEROABLE   0x0040
#define TFL_CCOMPAT    0x0080   /* primitives only (see type_ccompat) */
#define TFL_NICHE      0x0100   /* ?T uses T's niche (no flag byte) */
#define TFL_BUSY       0x0200   /* nominal: members being evaluated */
#define TFL_TYPEID     0x0400   /* reaches type_id/to_any (gets a type id) */
#define TFL_CCVISIT    0x0800   /* type_ccompat recursion guard */

/* Fixed type indices. */
enum {
    TID_INVALID, TID_VOID, TID_BOOL,
    TID_I8, TID_I16, TID_I32, TID_I64, TID_U8, TID_U16, TID_U32, TID_U64,
    TID_F32, TID_F64, TID_RUNE, TID_STRING, TID_ERROR, TID_ANY, TID_RAWPTR,
    TID_TYPE, TID_TYPEKIND,
    TID_FIRST_FREE
};

typedef struct Type {
    U8 kind;
    U8 bits;
    U16 flags;
    U32 a, b, c;
    U64 len;        /* arrays */
    U64 size;
    U32 align;
    U32 sym;        /* nominal: the declaring constant's symbol, 0 = anonymous */
    U32 module;     /* nominal: declaring module (field visibility) */
    U32 file, node; /* nominal: the type expression; for diagnostics/names */
    U32 owner;      /* nominal: symbol whose job completes it (suspension) */
    U32 inst;       /* nominal: the instantiation whose body created it, or 0 */
    U32 name_inst;  /* nominal: named after this instantiation (List(int)) */
    U32 typeid;     /* runtime type id (spec 12.5), 0 = none assigned */
    U32 cname;      /* block-scope nominal: interned canonical name, or 0 */
} Type;

typedef struct Field {
    U32 name;       /* interned name */
    U32 type;       /* field type / variant payload (0 = none) */
    U64 val;        /* struct: byte offset; enum: member value bits */
    U32 tok;        /* name token in the declaring file (Type.file) */
    U32 pub;        /* struct fields: declared pub */
} Field;

typedef struct TypeTab {
    Type *types;
    U32 n, cap;
    U32 *lists;
    U32 nlists, caplists;
    Field *fields;
    U32 nfields, capfields;
    U32 *htab;      /* structural interning: open addressing, 0 = empty */
    U32 hmask, hcount;
    U32 *ntab;      /* nominal memo: (file, node) -> type */
    U32 nmask, ncount;
} TypeTab;

extern TypeTab tt;

void types_init(void);
void types_free(void);

#define TYPE(t) (&tt.types[(t)])
#define TKIND(t) (tt.types[(t)].kind)
#define LIST_LEN(l) (tt.lists[(l)])
#define LIST_AT(l, i) (tt.lists[(l) + 1 + (i)])

U32 type_int(int bits, int is_signed);
U32 type_ptr(U32 elem);
U32 type_slice(U32 elem);
U32 type_opt(U32 elem);
U32 type_array(U32 elem, U64 len);
/* params/results: arrays of n type ids.  flags: TFL_UNSAFE, TFL_VARIADIC */
U32 type_fn(const U32 *params, U32 np, const U32 *results, U32 nr, int flags);
/* The same with a detail type (spec 10.5, err.detail.form): c of TY_FN; 0
 * for NoDetail and for functions that are not error functions. */
U32 type_fn_detail(const U32 *params, U32 np, const U32 *results, U32 nr, int flags, U32 detail);
U32 type_tuple(const U32 *elems, U32 n);

/* Nominal types, memoised by (file, node, instantiation): a type expression
 * inside a generic body denotes one type per instantiation (spec 5.20).
 * *created is set to 1 if the type is new. */
U32 type_nominal(int kind, U32 file, U32 node, U32 inst, int *created);
/* Appends a member record; returns its index.  Members of one type must be
 * appended contiguously, then attached with type_set_members. */
U32 type_add_field(U32 name, U32 type, U64 val, U32 tok, int pub);
void type_set_members(U32 t, U32 first, U32 count);

/* Structural queries ---------------------------------------------------- */
U32 type_base(U32 t);               /* strips distinct (repeatedly) */
int type_is_integer(U32 t);         /* integer or distinct of integer */
int type_is_float(U32 t);
int type_is_numeric(U32 t);
int type_is_signed(U32 t);          /* of the base integer type */
int type_int_bits(U32 t);           /* base integer/float/rune bits */
int type_is_nominal(U32 t);
int type_contains_type(U32 t);      /* mentions `type` (comptime only) */

/* Layout --------------------------------------------------------------- */
enum { LAY_OK, LAY_INCOMPLETE, LAY_CYCLE, LAY_TOO_BIG, LAY_COMPTIME };
/* Computes size, alignment, field offsets, zeroability and
 * C-compatibility of t and everything it contains by value.  On failure
 * *blocker is the offending type (the incomplete nominal type, the type on
 * the cycle, ...). */
int type_layout(U32 t, U32 *blocker);

/* C-compatibility (spec 14.12): 1 yes, 0 no, -1 if an incomplete nominal
 * type was reached (*blocker).  Variadic W functions are not C-compatible. */
int type_ccompat(U32 t, U32 *blocker);

/* Printing: canonical spelling (spec 5.20).  The callback names nominal
 * types (it is set by the checker, which knows symbols and modules). */
extern void (*type_name_hook)(U32 t, struct Buf *out);
void type_print(U32 t, struct Buf *out);
/* Formats into one of a few rotating static buffers (for diagnostics). */
const char *type_str(U32 t);

#endif
