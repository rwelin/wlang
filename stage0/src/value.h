/* value.h - compile-time constant values.
 *
 * A value is a 32-bit id.  Id 0 means "no value" (not comptime-known).  Ids
 * with VAL_TYPE_BIT set denote the type value (VAL_TYPE_OF(v)) without a
 * table entry; all other ids index the flat table vt.v.
 *
 *   VK_INT      u.i = the bits, normalised to the type's width (sign- or
 *               zero-extended to 64 bits); integers, runes, enums, distinct
 *   VK_FLOAT    u.f (an f32 value is stored rounded to float)
 *   VK_BOOL     u.i = 0 / 1
 *   VK_STRING   u.r.a = index into vt.strs
 *   VK_ERROR    u.r.a = symbol of the error declaration (0 = ok)
 *   VK_FN       u.r.a = function (Func id, see check.h)
 *   VK_FOREIGN  u.r.a = index into vt.strs (the C symbol)
 *   VK_NULL     `none` of an optional type
 *   VK_SOME     u.r.a = the payload value (type is the optional type)
 *   VK_AGG      struct (one value per field, in order) or array elements:
 *               u.r.a = start in vt.list, u.r.b = count
 *   VK_UNION    u.r.a = variant index, u.r.b = payload value or 0
 *   VK_ZERO     the zero value of `type` (T.{})
 */
#ifndef W_VALUE_H
#define W_VALUE_H

#include "base.h"
#include "arena.h"
#include "u64.h"

enum ValKind {
    VK_INVALID, VK_INT, VK_FLOAT, VK_BOOL, VK_STRING, VK_ERROR, VK_FN,
    VK_FOREIGN, VK_NULL, VK_SOME, VK_AGG, VK_UNION, VK_ZERO
};

typedef struct Val {
    U8 kind;
    U32 type;
    union {
        U64 i;
        double f;
        struct { U32 a, b; } r;
    } u;
} Val;

typedef struct ValTab {
    Val *v;
    U32 n, cap;
    U32 *list;
    U32 nlist, caplist;
    Str *strs;
    U32 nstrs, capstrs;
    Arena arena;
} ValTab;

extern ValTab vt;

#define VAL_TYPE_BIT 0x80000000UL
#define VAL_OF_TYPE(t) ((U32)((t) | VAL_TYPE_BIT))
#define VAL_IS_TYPE(v) (((v) & VAL_TYPE_BIT) != 0)
#define VAL_TYPE_OF(v) ((U32)((v) & ~VAL_TYPE_BIT))
#define VAL(id_) (&vt.v[(id_)])

void values_init(void);
void values_free(void);

U32 val_int(U32 type, U64 bits);
U32 val_float(U32 type, double f);
U32 val_bool(int b);
U32 val_string(Str s);          /* copies nothing: s must outlive vt */
U32 val_string_copy(const char *p, U32 len);
U32 val_simple(int kind, U32 type, U32 a, U32 b);
U32 val_list(const U32 *items, U32 n);  /* returns the start index */

/* Integer arithmetic in a W integer type of `bits` bits (8..64), signed or
 * not, with W's trapping semantics (spec 5.2). */
enum { VOP_OK, VOP_OVERFLOW, VOP_DIVZERO, VOP_SHIFT };
U64 vint_norm(U64 v, int bits, int sgn);
/* Does v (a signed 64-bit value if vsigned, else unsigned) fit in the type? */
int vint_fits(U64 v, int vsigned, int bits, int sgn);
/* op is a token kind (T_PLUS, T_PLUSPCT, T_SHL, ...).  For shifts b is the
 * count with signedness bsgn. */
int vint_binop(int op, U64 a, U64 b, int bits, int sgn, int bsgn, U64 *r);
int vint_neg(U64 a, int bits, int sgn, U64 *r);
U64 vint_not(U64 a, int bits, int sgn);
int vint_cmp(U64 a, U64 b, int sgn);

double u64_to_double(U64 v, int sgn);
/* Truncates toward zero; returns 0 if NaN or out of range of the type. */
int double_to_int(double d, int bits, int sgn, U64 *r);
/* min/max of floats (spec builtin.minmax.float): 1 if the result is a, 0 if
 * it is b.  A NaN operand is the result (a if both are); otherwise the
 * smaller (is_max: larger) value, with -0.0 below +0.0. */
int flt_minmax_a(double a, double b, int is_max);

#endif
