/* ir.h - the W intermediate representation (docs/ir.md is the full
 * specification; this header is the C view of it).
 *
 * One IR, three consumers (design.md 11a): the interpreter (interp.c), the
 * C emitter and later the native backends.  The IR is
 *   - typed: every register has a W type (a type-table id); layouts come
 *     from the type table, the IR spells out every byte offset;
 *   - register based, not SSA: each function has numbered virtual
 *     registers (1..nregs, 0 = none) that may be assigned many times;
 *     parameters are registers 1..nparams;
 *   - explicit control flow: basic blocks, each ending in exactly one
 *     terminator (JMP, BR, SWITCH, RET, UNREACHABLE);
 *   - explicit safety: every check of spec 17 is an instruction or a
 *     trapping variant of an operation, with a site descriptor (IrSite)
 *     giving kind, position and condition text; defers, contracts and
 *     boxed locals are already lowered.
 * Everything lives in flat arrays of the global module `irm` referenced by
 * 32-bit indices (design.md 12.2).
 */
#ifndef W_IR_H
#define W_IR_H

#include "base.h"
#include "u64.h"
#include "file.h"

enum IrOp {
    IR_NOP,
    /* values */
    IR_CONST,       /* dst = consts[a]                 (scalar types)      */
    IR_BLOB,        /* dst = blobs[a]                  (any type)          */
    IR_STR,         /* dst = string at data[a], length b (static, gen 0)   */
    IR_ZERO,        /* dst = zero value of the type                        */
    IR_FUNC,        /* dst = function value of IR function a               */
    IR_MOV,         /* dst = a                                             */
    /* arithmetic; type = operand/result type; T = traps (site) */
    IR_ADD, IR_SUB, IR_MUL,     /* integers: T overflow; floats: IEEE     */
    IR_DIV, IR_REM,             /* integers: T division / overflow        */
    IR_NEG,                     /* integers: T overflow                   */
    IR_ADDW, IR_SUBW, IR_MULW,  /* wrapping (integers only)               */
    IR_AND, IR_OR, IR_XOR,
    IR_SHL, IR_SHR,             /* b: count, any integer type; T shift    */
    IR_NOT,                     /* bitwise complement                      */
    IR_LNOT,                    /* bool !                                  */
    IR_ABS,                     /* integers: T overflow                   */
    IR_MIN, IR_MAX,
    IR_ADDC, IR_SUBC, IR_MULC,  /* dst = wrapped, c = bool "no overflow"  */
    /* comparisons: dst bool, type = operand type */
    IR_EQ, IR_NE, IR_LT, IR_LE, IR_GT, IR_GE,
    /* conversions: type = result type, operand type from the register */
    IR_CAST,        /* spec 7.9 cast; T cast                               */
    IR_TRUNC,       /* truncate(T, x)                                      */
    IR_BITCAST,     /* bitcast(T, x)                                       */
    /* aggregates (registers holding a value in target layout) */
    IR_EXTRACT,     /* dst = bytes of a at offset b (type of dst)          */
    IR_INSERT,      /* bytes of dst at offset b = a (dst is read and written) */
    IR_EXTRACTI,    /* dst = element b (index reg) of array register a     */
    IR_INSERTI,     /* element b of array register dst = a                 */
    /* references */
    IR_CHKGEN,      /* T stale/poison unless a's header generation matches */
    IR_LOAD,        /* dst = memory at a.addr + b                          */
    IR_STORE,       /* memory at a.addr + b = c ; type = stored type       */
    IR_REFOFF,      /* dst = a + b bytes (addr += b, hoff += b)            */
    IR_REFIDX,      /* dst = a + b * size_of(pointee of dst)               */
    IR_SUBSLICE,    /* dst = a[b..c] (a: slice, string or *[N]T)           */
    IR_FRAMEREF,    /* dst = reference to the frame's boxes at offset a    */
    IR_MKANY,       /* dst = any{ref a, type id b}                         */
    /* checks */
    IR_CHKBOUNDS,   /* T bounds unless 0 <= a < b                          */
    IR_CHKSLICE,    /* T bounds unless 0 <= a <= b <= c                    */
    IR_CHKSTRB,     /* T string boundary unless b is a code point boundary
                     * of string a (0 <= b <= len(a) already checked)      */
    IR_CHK,         /* T (site kind) unless bool a is true                 */
    IR_CHKTID,      /* T any type unless any a has type id b               */
    IR_TRAP,        /* T (site kind); a = list of message arguments        */
    /* calls; dst = list of result registers (0 = none) */
    IR_CALL,        /* a = IR function, b = argument list                  */
    IR_CALLI,       /* a = function value register, b = argument list      */
    IR_CALLF,       /* a = foreign symbol (data offset), c = its length,
                     * b = argument list; dst list has <= 1 entry          */
    IR_INTRIN,      /* a = intrinsic (IrIntrin), b = argument list,
                     * type = the $T of a generic intrinsic or 0           */
    IR_DSTORE,      /* the invocation's detail slot, if any, = a (spec 10.5);
                     * type = the detail type                              */
    /* frame region (spec 14.6) */
    IR_FRAME_ENTER, /* a = box bytes; first instruction when present       */
    IR_FRAME_EXIT,  /* before every RET of a function with FRAME_ENTER     */
    /* instrumentation (spec 23; only with --instrument=zones) */
    IR_ZONE_BEGIN,  /* zone named by data[a], length b begins              */
    IR_ZONE_END,    /* the innermost open zone ends                        */
    IR_COUNT,       /* counter data[a], length b += int register c (0: 1)  */
    /* terminators */
    IR_JMP,         /* a = block                                           */
    IR_BR,          /* a = bool, b = block if true, c = block if false     */
    IR_SWITCH,      /* a = integer register, b = list of (const, block)
                     * pairs, c = default block                            */
    IR_RET,         /* a = list of result registers                        */
    IR_UNREACHABLE,
    IR_OP_COUNT
};

/* Intrinsics (IR_INTRIN): the std/raw functions (spec 18.5), runtime
 * table lookups and the few library primitives that are not W code. */
enum IrIntrin {
    IN_NONE,
    IN_RAW_OFFSET, IN_RAW_DIFF, IN_RAW_LOAD, IN_RAW_STORE, IN_RAW_COPY,
    IN_RAW_FILL, IN_RAW_INIT_HEADER, IN_RAW_HEADER_GEN, IN_RAW_HEADER_FLAGS,
    IN_RAW_HEADER_SIZE, IN_RAW_BUMP_GEN, IN_RAW_MAKE_PTR, IN_RAW_MAKE_SLICE,
    IN_RAW_MAKE_STRING, IN_RAW_BLOCK_OF, IN_RAW_SLICE_BLOCK, IN_RAW_STRING_BLOCK,
    IN_TYPE_NAME,       /* (u32 type id) -> string                         */
    IN_ERROR_NAME,      /* (Error) -> string                               */
    IN_ERROR_MESSAGE,   /* (Error) -> string                               */
    IN_UTF8_DECODE,     /* (string, int) -> (rune, int); generation-checked */
    IN_FMT_F64,         /* (buf []u8, x f64) -> int: shortest round-trip
                         * decimal form; generation-checked                */
    IN_COUNT
};

/* Site kinds (spec 17.1); IrSite.kind. */
enum IrSiteKind {
    SITE_NONE, SITE_CALL, SITE_ASSERT, SITE_AUDIT, SITE_REQUIRES, SITE_ENSURES,
    SITE_PANIC, SITE_BOUNDS, SITE_STRB, SITE_STALE, SITE_PLACEHOLDER,
    SITE_OVERFLOW, SITE_DIVISION, SITE_SHIFT, SITE_CAST, SITE_UNWRAP,
    SITE_ANYTYPE, SITE_EXIT, SITE_COUNT
};

/* IrIns.flags of IR_CALL / IR_CALLI (spec 10.5, docs/ir.md 4.7) */
#define IRI_DETAIL 0x01 /* the last dst register receives the detail result */
#define IRI_DFWD   0x02 /* the callee gets this invocation's detail slot   */

typedef struct IrIns {
    U8 op;
    U8 flags;
    U16 aux;
    U32 type;
    U32 dst, a, b, c;
    U32 site;
} IrIns;

typedef struct IrBlock {
    U32 first, n;       /* instructions irm.ins[first .. first+n) */
} IrBlock;

typedef struct IrSite {
    U8 kind;
    U32 file, off;      /* position (byte offset in prog.files[file]) */
    U32 func;           /* IR function containing the site */
    U32 cond, cond_len; /* condition source text: data[cond..+cond_len] */
    U32 fmt, fmt_len;   /* message format (assert/panic) in data, or 0 */
    U32 op;             /* operator token kind (overflow, division, shift) */
} IrSite;

/* IrFunc.flags */
#define IRF_CREATED  1
#define IRF_LOWERED  2
#define IRF_FRAME    4  /* has FRAME_ENTER / FRAME_EXIT */
#define IRF_THUNK    8  /* synthetic compile-time thunk (ir_thunk) */
#define IRF_TEST    16

typedef struct IrFunc {
    U32 func;           /* checker Func id (0 for thunks) */
    U32 type;           /* function type (TY_FN) */
    U32 flags;
    U32 name, name_len; /* display name in data ("main.f", "std/fmt.print") */
    U32 nparams;        /* registers 1..nparams */
    U32 reg0, nregs;    /* register types: irm.regs[reg0 + r - 1] */
    U32 block0, nblocks;
    U32 box_size;       /* bytes of boxed locals (IRF_FRAME) */
    U32 nres;           /* number of results */
} IrFunc;

/* Relocations inside blobs (IR_BLOB): references that are only known to
 * the consumer (addresses of static data, functions, the poison header). */
enum { RELOC_STR, RELOC_FN, RELOC_POISON_PTR, RELOC_POISON_FN };
typedef struct IrReloc {
    U32 at;             /* byte offset in the blob */
    U32 kind;
    U32 target;         /* RELOC_STR: data offset; RELOC_FN: IR function */
    U32 len;            /* RELOC_STR: string length */
} IrReloc;

typedef struct IrBlob {
    U32 type;
    U32 off, size;      /* bytes in irm.blobdata */
    U32 reloc0, nrelocs;
} IrBlob;

typedef struct IrModule {
    IrFunc *funcs;      U32 nfuncs, capfuncs;
    IrIns *ins;         U32 nins, capins;
    IrBlock *blocks;    U32 nblocks, capblocks;
    U32 *regs;          U32 nregs, capregs;     /* register types */
    U32 *lists;         U32 nlists, caplists;   /* operand lists: [n, items] */
    U64 *consts;        U32 nconsts, capconsts;
    IrSite *sites;      U32 nsites, capsites;
    U8 *data;           U32 ndata, capdata;     /* static data (string bytes) */
    U8 *blobdata;       U32 nblobdata, capblobdata;
    IrBlob *blobs;      U32 nblobs, capblobs;
    IrReloc *relocs;    U32 nrelocs, caprelocs;
    U32 *func_ir;       U32 cap_func_ir;        /* checker Func -> IR function */
    U32 *strtab;        U32 strmask, strcount;  /* data dedup: hash of strings */
    /* runtime tables (spec 10.2, 12.5): data offsets/lengths per id */
    U32 *err_name, *err_name_len, *err_msg, *err_msg_len;
    U32 nerr;
    U32 *tname, *tname_len;
    U32 ntid;
    int audits;         /* build mode: audits enabled (spec 20) */
    int ct;             /* compile-time module (made before checking): type
                         * ids are provisional (the type index), see IR_TID */
    U32 intrin_of_func_valid;
} IrModule;

extern IrModule irm;

#define IR_LIST_LEN(l) (irm.lists[(l)])
#define IR_LIST_AT(l, i) (irm.lists[(l) + 1 + (i)])
#define IR_REGTYPE(f, r) (irm.regs[irm.funcs[(f)].reg0 + (r) - 1])

/* Registers are classified by how backends hold them (docs/ir.md 2). */
enum { RC_INT, RC_FLOAT, RC_AGG };
int ir_class(U32 t);            /* RC_* of a W type */
int ir_int_bits(U32 t);         /* RC_INT: 8, 16, 32, 64 */
int ir_int_signed(U32 t);
U32 ir_size(U32 t);             /* bytes (type values: 4) */
U32 ir_align(U32 t);
/* Fixed parts of the reference layouts (spec 14.2). */
#define REF_ADDR 0
#define REF_GEN 8
#define REF_HOFF 12
#define REF_LEN 16
#define ANY_TID 16
/* Optional layout: is it a niche optional, and where is the flag / niche. */
int ir_opt_niche(U32 opt);      /* 1: niche; 2: niche on len (slices, strings) */
U32 ir_union_payload_off(U32 u);

/* Runtime type id of type t (spec 12.5).  In the compile-time module the
 * ids are not assigned yet and the type index stands in for them. */
#define IR_TID(t) (irm.ct ? (U32)(t) : TYPE(t)->typeid)

/* Initialises the module after a successful check_program, or (ct) the
 * compile-time module before checking. */
void ir_init(int audits);
void ir_init_ct(void);
/* Forgets the IR functions of checker Funcs >= from that were discarded
 * (an aborted checker job): non-instantiations, or past prog.nfuncs. */
void ir_forget_funcs(U32 from);
void ir_free(void);
/* IR function of a checked function (created on first use, not lowered). */
U32 ir_func_of(U32 func);
/* Lowers IR function f if it is not lowered yet.  Returns 1 on success, 0
 * if its body has not been checked (successfully); *need is then the
 * checker Func that must be checked first. */
int ir_lower(U32 f, U32 *need);
/* For compile-time execution (stage 3b): an IR function without
 * parameters that evaluates the checked expression `node` of `file` and
 * returns its value (converted to `type` if the node carries an implicit
 * conversion).  The expression may only refer to constants, functions and
 * builtins (no locals). */
U32 ir_thunk(U32 file, U32 ann, U32 node, U32 type);
/* A thunk that evaluates requires clause `clause` (an N_CONTRACT) of Func
 * func with its parameters bound to constant values args[i] (0 for a
 * parameter the clause does not use); a variadic parameter is bound to a
 * slice of length varlen whose elements are unavailable.  Returns bool. */
U32 ir_clause_thunk(U32 func, U32 clause, const U32 *args, U32 varlen);
/* Source text of the expression at node n of f (for messages). */
void ir_expr_text(File *f, U32 n, const char **p, U32 *len);
/* Lowers every checked function (root module only unless all_modules). */
void ir_lower_all(int all_modules);
/* Readable dump (w dump-ir). */
void ir_dump_func(Buf *out, U32 f);
void ir_dump(Buf *out, int all_modules);
/* Static data helpers. */
U32 ir_data_str(const char *p, U32 len);        /* deduplicated */
/* Intrinsic id for a checker function implemented by the compiler, or 0. */
int ir_intrin_of_func(U32 func);
int ir_intrin_of_sym(U32 sym);
/* Zero / poison value bytes of a type (with relocations) as a blob. */
U32 ir_zero_blob(U32 t);
U32 ir_poison_blob(U32 t);
/* Is the zero value of t all zero bytes?  (Not for ?[]T / ?string inside.) */
int ir_zero_is_bytes(U32 t);
extern const char *const ir_op_names[];
extern const char *const ir_intrin_names[];
extern const char *const ir_site_names[];

#endif
