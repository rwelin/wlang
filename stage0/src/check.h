/* check.h - the whole program: modules, symbols, functions, the checked AST.
 *
 * This is the interface between the checker (stage 2) and the later stages
 * (IR lowering + interpreter, C emitter).  Everything is a flat global
 * table indexed by 32-bit ids; id 0 is "none" in every table.
 *
 * Program structure
 *   prog.files[i]    every loaded source file (File, see file.h); file ids
 *                    are indices.  Files of one module are contiguous.
 *   prog.mods[m]     modules (one directory each, spec 11).  mods[0] is the
 *                    root module (canonical path "", shown as "main").
 *   prog.syms[s]     symbols: module-scope declarations, imports, locals,
 *                    parameters, bindings, universe names, tests.
 *   prog.funcs[f]    every function literal that has a body (module-level,
 *                    local and nested), plus each test block.
 *
 * Checked-AST annotations live in *annotation sets* (AnnSet, prog.anns).
 * Each file has a base set covering all its nodes (File.ann_*, set id
 * File.ann).  Every instantiation of a generic function or type function
 * (Inst) gets its own set covering just the nodes of the generic N_FN
 * (first .. node, see ast.h), so the same AST is annotated independently
 * per instantiation and every instantiation can be lowered at any time.
 * Func.ann names the set a function's annotations are in.  Accessors
 * index set->type[n - set->lo] etc.  Annotations (per node n):
 *   ann_type[n]  type of expression node n as it was checked (after untyped
 *                literal typing, before the implicit conversion in
 *                ann_conv).  Type expressions have type TID_TYPE.  Calls
 *                without results: TID_VOID; with several results: a
 *                TY_TUPLE.  0 for nodes that were not checked (generic
 *                bodies, code after an error).
 *   ann_val[n]   the comptime-known value of n (value.h), or 0.  Every
 *                constant expression, type expression, enum member, ... is
 *                folded here; stage 3 adds values that need execution.
 *   ann_conv[n]  implicit conversion applied where n is used (spec 7.1.4):
 *                CONV_WRAP (T -> ?T), CONV_ANY (argument of a ..any
 *                parameter: boxed caller temporary), CONV_POISON (the
 *                return placeholder `_`).
 *   ann_kind[n] / ann_ref[n]   resolution, by node kind:
 *     N_IDENT        ref = symbol (0 for `_`)
 *     N_SELECT       kind RK_MODULE (ref = symbol), RK_FIELD / RK_FIELD_DEREF
 *                    (ref = field index within the struct), RK_PAYLOAD /
 *                    RK_PAYLOAD_DEREF (ref = variant index; value ?P),
 *                    RK_MEMBER (enum member index), RK_VARIANT (payloadless
 *                    variant value or constructor; ref = variant index)
 *     N_IMPLICIT_SEL RK_MEMBER / RK_VARIANT as above
 *     N_CALL         RK_CALL_DIRECT (ref = Func), RK_CALL_FOREIGN (ref =
 *                    symbol of the #foreign constant), RK_CALL_VALUE (through
 *                    a function value), RK_CALL_BUILTIN (ref = BI_*),
 *                    RK_CALL_VARIANT (ref = variant index), RK_CALL_RAW
 *                    (a generic std/raw intrinsic: load, store, make_ptr,
 *                    make_slice, block_of, slice_block; ref = its symbol;
 *                    $T is the type argument or the argument's type)
 *     N_INDEX        RK_INDEX_ARRAY / _PTR_ARRAY / _SLICE / _STRING
 *     N_SLICE        same kinds as N_INDEX
 *     N_FN           ref = Func (literals with a body)
 *     N_FOR          RK_FOR_RANGE / _ARRAY / _PTR_ARRAY / _SLICE / _STRING;
 *                    ref = symbol of the first binding (the second binding,
 *                    if any, is ref + 1; `_` bindings still get symbols)
 *     N_VAR, N_CONST (local), N_PARAM, N_COND_BIND   ref = the declared symbol
 *     N_DEFINE       each left N_IDENT carries its symbol; ann_kind[lhs] is
 *                    RK_DECLARE for a new variable, 0 for an assignment
 *     N_SWITCH       RK_SWITCH_VALUE / _UNION / _UNION_PTR / _ANY
 *     N_CASE         (union / any cases) the binding N_IDENT carries its
 *                    symbol; for an `any` case, ann_val of the type
 *                    expression is the type
 *     N_BREAK, N_CONTINUE   ref = the target loop node
 *     N_WHILE, N_FOR ann_conv = LOOP_BROKEN if some break targets the loop
 *     N_UNARY &      the root local of the place is marked SF_BOXED
 *     N_PARAM        ref = the parameter symbol; in an instantiation a
 *                    compile-time parameter has kind RK_CTPARAM and ref 0
 *   A local variable whose address is taken anywhere is SF_BOXED (spec
 *   14.6).
 *
 * Functions: Func.sym is the constant naming it (0 for anonymous literals),
 * Func.node its N_FN (or N_TEST), Func.type its function type.  Generic and
 * type functions (with $ parameters or a `type` result) have no Func of
 * their own: their symbols carry SF_GENERIC / SF_TYPEFN, and every
 * instantiation (Inst, spec 12.1) is a Func with FN_F_INST whose type has
 * only the runtime parameters (none for a type function, all of whose
 * parameters are compile-time).  Calls of an instantiation are ordinary
 * RK_CALL_DIRECT calls of that Func.
 */
#ifndef W_CHECK_H
#define W_CHECK_H

#include "file.h"
#include "types.h"
#include "value.h"

enum SymKind {
    SK_NONE,
    SK_CONST,       /* constant (module or local); val = its value */
    SK_IMPORT,      /* module-scope import; val = module index */
    SK_VAR,         /* local variable */
    SK_PARAM,       /* function parameter (immutable) */
    SK_BIND,        /* for / if / while / case binding (immutable) */
    SK_RESULT,      /* named result, visible only in ensures */
    SK_BUILTIN,     /* universe builtin function; val = BI_* */
    SK_TEST         /* a test block (not in any scope); node = N_TEST */
};

enum SymState { SS_UNRESOLVED, SS_RUNNING, SS_WAITING, SS_DONE, SS_ERROR };

/* Sym.flags */
#define SF_PUB        0x0001
#define SF_GLOBAL     0x0002   /* module scope */
#define SF_READ       0x0004   /* local: read somewhere */
#define SF_BOXED      0x0008   /* local: address taken (spec 14.6) */
#define SF_PUBLISHED  0x0010   /* nominal type id known before completion */
#define SF_GENERIC    0x0020   /* generic function (has $ parameters) */
#define SF_TYPEFN     0x0040   /* type function (result `type`) */
#define SF_UNIVERSE   0x0080
#define SF_ALIAS      0x0100   /* universe alias of a std/core symbol (val) */
#define SF_BLANK      0x0200   /* declared as `_` */

typedef struct Sym {
    U8 kind, state;
    U16 flags;
    U32 name;       /* interned id */
    U32 module;
    U32 file;       /* declaring file (0 for universe) */
    U32 node;       /* declaring node */
    U32 tok;        /* name token */
    U32 type;
    U32 val;        /* value (SK_CONST), module (SK_IMPORT), builtin id */
    U32 func;       /* locals: the Func they belong to; 0 at module scope */
    U32 job;        /* module-scope constants and tests: their job */
} Sym;

typedef struct Module {
    char *path;     /* canonical path: "" (root), "std/core", "lib/x" */
    char *dir;      /* directory on disk */
    U32 first_file, nfiles;
    int is_std;
} Module;

/* Func.flags */
#define FN_F_UNSAFE        1   /* unsafe fn: body is an unsafe context */
#define FN_F_LOCAL_IMPURE  2
#define FN_F_IMPURE        4   /* after the purity fixpoint */
#define FN_F_TEST          8
#define FN_F_CHECKED      16   /* body checked without errors */
#define FN_F_INST         32   /* instantiation of a generic or type function */
#define FN_F_DEAD         64   /* created by an aborted checker job: unused */

enum ImpureReason {
    IMP_NONE, IMP_UNSAFE_FN, IMP_UNSAFE_BLOCK, IMP_PARALLEL, IMP_WRITE,
    IMP_FNVALUE, IMP_PANIC, IMP_CALLS
};

typedef struct Func {
    U32 file, node;     /* the N_FN (or N_TEST) */
    U32 sym;            /* naming constant, or 0 */
    U32 type;
    U32 module;
    U32 parent;         /* enclosing Func for nested literals, else 0 */
    U32 owner;          /* parent == 0: the module-scope constant being checked, or 0 */
    U32 flags;
    U32 reason;         /* ImpureReason (local, or IMP_CALLS) */
    U32 rfile, roff;    /* where the local reason occurs */
    U32 rname;          /* IMP_WRITE: the root name written through, or 0 */
    U32 via;            /* IMP_CALLS: the callee that made it impure */
    U32 contracts;      /* number of requires clauses */
    U32 ann;            /* annotation set of its body */
    U32 job;            /* checker job that checks the body (0: inline) */
    U32 inst;           /* FN_F_INST: the Inst */
    /* the runtime parameters (bit i: parameter i) each of the first 4
     * requires clauses uses, REQ_UNKNOWN if not evaluable from arguments
     * (see check_ct.c); nreq = number of requires clauses */
    U32 reqm[4], nreq;
} Func;

/* An annotation set: annotations of nodes lo .. lo+n-1 of a file. */
typedef struct AnnSet {
    U32 file, lo, n;
    U32 *type, *val, *ref;
    U8 *kind, *conv;
} AnnSet;

/* An instantiation (spec 12.1): a generic function or type function
 * applied to compile-time arguments, cached by (generic, arguments). */
enum { IS_RUNNING, IS_DONE, IS_FAILED };
typedef struct Inst {
    U32 file, node;     /* the generic N_FN */
    U32 name;           /* its name (interned) */
    U32 module;
    U32 sym;            /* the generic's module-scope symbol, or 0 (local) */
    U32 args, nargs;    /* prog.iargs / prog.inames [args .. args+nargs) */
    U32 hash, next;     /* cache chain */
    U32 func;           /* the instance Func */
    U32 ann;            /* its annotation set */
    U32 job;
    U32 result;         /* type function: the resulting type (a type value) */
    U32 site_file, site_off;   /* first call site */
    U32 parent;         /* Inst whose body made that call, or 0 */
    U8 state, typefn, published;
} Inst;

/* Builtin functions (Appendix A). */
enum Builtin {
    BI_NONE, BI_LEN, BI_CAST, BI_TRUNCATE, BI_BITCAST, BI_TO_ANY, BI_FROM_ANY,
    BI_ANY_IS, BI_ANY_ID, BI_ANY_TYPE_NAME, BI_IS_C_COMPATIBLE, BI_UNWRAP,
    BI_MIN, BI_MAX, BI_ABS, BI_ADD_CHECKED, BI_SUB_CHECKED, BI_MUL_CHECKED,
    BI_SIZE_OF, BI_ALIGN_OF, BI_TYPE_OF, BI_TYPE_NAME, BI_TYPE_ID,
    BI_TYPE_KIND, BI_IS_ZEROABLE, BI_ERROR_NAME, BI_ERROR_MESSAGE, BI_PANIC,
    BI_OLD, BI_TYPE_INFO, BI_OFFSET_OF,
    BI_COUNT
};

/* ann_conv */
enum { CONV_NONE, CONV_WRAP, CONV_ANY, CONV_POISON };
/* ann_conv of an N_WHILE / N_FOR node */
#define LOOP_BROKEN 1

/* ann_kind */
enum {
    RK_NONE, RK_MODULE, RK_FIELD, RK_FIELD_DEREF, RK_PAYLOAD,
    RK_PAYLOAD_DEREF, RK_MEMBER, RK_VARIANT,
    RK_CALL_DIRECT, RK_CALL_FOREIGN, RK_CALL_VALUE, RK_CALL_BUILTIN,
    RK_CALL_VARIANT, RK_CALL_RAW,
    RK_INDEX_ARRAY, RK_INDEX_PTR_ARRAY, RK_INDEX_SLICE, RK_INDEX_STRING,
    RK_FOR_RANGE, RK_FOR_ARRAY, RK_FOR_PTR_ARRAY, RK_FOR_SLICE, RK_FOR_STRING,
    RK_DECLARE,
    RK_SWITCH_VALUE, RK_SWITCH_UNION, RK_SWITCH_UNION_PTR, RK_SWITCH_ANY,
    RK_CTPARAM
};

/* A call whose `requires` clauses might be decidable at compile time
 * (spec 9.5 constant-argument clauses): recorded for stage 3. */
typedef struct PendingCall {
    U32 file, node;     /* the N_CALL */
    U32 ann;            /* annotation set of the call */
    U32 func;           /* callee */
    U32 cmask;          /* runtime parameters with comptime-known arguments
                         * (the variadic one: the argument count is known) */
} PendingCall;

typedef struct Prog {
    Ctx ctx;
    File **files;
    U32 nfiles, capfiles;
    U32 *file_module;
    Module *mods;
    U32 nmods, capmods;
    Sym *syms;
    U32 nsyms, capsyms;
    Func *funcs;
    U32 nfuncs, capfuncs;
    PendingCall *pcalls;
    U32 npcalls, cappcalls;
    AnnSet *anns;
    U32 nanns, capanns;
    Inst *insts;
    U32 ninsts, capinsts;
    U32 *iargs, *inames;    /* instantiation arguments (values) and $ names */
    U32 niargs, capiargs, capinames;
    U32 *itab;              /* instantiation cache: hash -> first Inst */
    U32 itmask;
    U32 *mtab;          /* module scope: (module, name) -> symbol */
    U32 mtmask, mtcount;
    U32 *univ;          /* universe: name id -> symbol (size univ_cap) */
    U32 univ_cap;
    U32 *tests;         /* test symbols */
    U32 ntests, captests;
    U32 core_module;    /* std/core */
    U32 tid_nodetail;   /* std/core.NoDetail once resolved (spec 10.5), or 0 */
    U32 *error_syms;    /* error declarations sorted by canonical name;
                         * error id = index + 1 (assigned after checking) */
    U32 nerrors;
    const char *std_root, *proj_root;
} Prog;

extern Prog prog;

/* Options and entry points (driver). */
typedef struct CheckOptions {
    const char *path;       /* file or directory */
    const char *std_root;
    const char *proj_root;  /* 0: the directory of path */
    int require_main;
    unsigned long ct_steps; /* compile-time step limit (0: 10^9, spec 13.5) */
    int all_tests;          /* w test --all */
} CheckOptions;

/* Loads, parses and checks the whole program; returns 1 if there were no
 * errors.  Diagnostics go through diag.h. */
int check_program(const CheckOptions *opt);
/* The readable dump used by golden tests (w dump-types). */
void dump_types(Buf *out, int all_modules);
/* A value as dump-types prints it. */
void dump_val(Buf *out, U32 v);
/* A value as a canonical instantiation argument (spec 5.20). */
void canon_val(Buf *out, U32 v);
void check_free(void);

/* Helpers usable by later stages. */
U32 mod_lookup(U32 module, U32 name);
const char *module_display(U32 m);  /* "main" for the root module */
/* Canonical name of a module-scope symbol: "std/core.System", "main.f". */
void sym_canonical(U32 s, Buf *out);
/* The display name of a function (spec 9.9). */
void func_display(U32 func, Buf *out);
U32 error_id(U32 error_sym);        /* 1.. (numbered before checking); 0 for ok */
/* Display name of an instantiation: "std/mem.new(int)". */
void inst_name(U32 inst, Buf *out);
/* The annotation set of file f / of a Func. */
#define FILE_ANN(fid) (prog.files[(fid)]->ann)

#endif
