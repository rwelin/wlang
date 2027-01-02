// check: the checker (spec §5–§13, §16, §23; generics in generic.w,
// compile-time execution in ctexec.w).
//
// Structure (compiler/README.md has the overview):
//
// - check.w (this file): the checker state, units and diagnostics,
//   symbols and scopes, module-scope declarations, the job queue, purity,
//   the entry point.
// - texpr.w: type expressions and the definitions of nominal types.
// - expr.w: expressions (typing, literal typing, places, folding).
// - call.w: calls, builtins, composite literals.
// - stmt.w: statements and function bodies.
// - value.w: compile-time values and folding arithmetic.
// - macro.w: quotes, invocations, tags (spec §24); lint.w: lints (§24.8).
// - supplied.w: the std functions whose bodies the compiler supplies.
//
// Order independence (decl.order.module) is demand driven: every
// module-scope declaration is resolved (type and value) when first
// needed, with a three-state mark that detects cycles (E0309).  Function
// and test bodies are jobs, run after all declarations; a body only needs
// the signatures it uses.  Compile-time execution follows the same scheme: evaluating a call at compile time checks the callee's body
// on demand (a body being checked is the `busy` state, E0907).
//
// Units (diag.report.per_unit): each module-scope declaration, each
// function body and each test body is a unit; only the first error of a
// unit is recorded.  An erroneous declaration gets the type T_ERR, which
// is compatible with everything, so dependent units report nothing
// (diag.report.cascade).
//
// Generics (generic.w) are instantiated per call with their own
// annotation sets; compile-time execution (ctexec.w) runs through
// Options.ct, implemented by module ct (lowering + interpreter).  An
// expression whose value is unknown after an error elsewhere has the
// deferred value V_DEFER, compatible with everything.
sort   :: import "std/sort"
str    :: import "std/str"
io     :: import "std/io"
core   :: import "std/core"
vec    :: import "vec"
intern :: import "intern"
lex    :: import "lex"
ast    :: import "ast"
load   :: import "load"
diag   :: import "diag"
types  :: import "types"
flt    :: import "std/rt/flt"
source :: import "source"
syn    :: import "syn"
ir     :: import "ir"
mem    :: import "std/mem"

Tok  :: lex.Tok
Kind :: ast.Kind

T_ERR     :: types.T_ERR
T_UNKNOWN :: types.T_UNKNOWN
T_BOOL    :: types.T_BOOL
T_INT     :: types.T_INT
T_STRING  :: types.T_STRING
T_ERROR   :: types.T_ERROR
T_TYPE    :: types.T_TYPE
T_ANY     :: types.T_ANY
T_RAWPTR  :: types.T_RAWPTR

pub Options :: struct {
    pub lib:     bool       // no main required (w check --lib, w test)
    pub all_tests: bool     // --all: the tests of every project module are selected (test.decl.selected)
    pub audits:  bool       // audits enabled (for constant-argument requires audit clauses)
    pub clock:   ?*core.Clock   // for the phase times of --stats
    pub ct:      ?CtHooks   // compile-time execution (none: every evaluation fails)
    pub ct_steps: i64       // limit.ct.steps (0: the default 10^9)
    pub instrument: string  // build_option("instrument"): "off" (also ""), "zones" or "functions"
    pub trace_off: bool     // build_option("error_trace") is "off": no error trace at run time (err.trace.off)
    pub target:  string     // build_option("target"): "c", "linux-aarch64" or "" (interpreted: "interp")
    pub lint:    LintMode   // --lint (lint.when, lint.severity)
    pub explain: bool       // --explain-expansion: the notes of a diagnostic show the expansion's code
    pub lint_trace: string  // --lint-trace=NAME: the view queries and reports of lint NAME, to lint_out
    pub lint_out: ?*io.Writer
}

// Phase times in nanoseconds (with Options.clock).
pub Times :: struct {
    pub decls:  i64
    pub bodies: i64
    pub rest:   i64
}

// ---- symbols --------------------------------------------------------------

pub SymKind :: enum u8 { none_; const_; var_; param; binding; module_; builtin; type_; ok_; result_; expand; lint_ }

// Symbol flags.
pub S_PUB     : u16 : 1
pub S_ERR     : u16 : 2      // erroneous declaration: uses are silent
pub S_READ    : u16 : 4      // a variable that has been read (stmt.error.unread_var)
pub S_GENERIC : u16 : 8      // a generic function or type function
pub S_LOCAL   : u16 : 16     // block scope
pub S_BOXED   : u16 : 32     // a local whose address is taken (mem.box.def)
pub S_TAGS    : u16 : 128    // its tags are being evaluated (decl.tag.value)
pub S_DEP     : u16 : 512    // a local of an instantiation that depends on its compile-time parameters (ct.dep.param, set_dep)

pub Sym :: struct {
    pub kind:   SymKind
    pub state:  u8          // 0 unresolved, 1 being resolved, 2 done
    pub flags:  u16
    pub name:   u32
    pub file:   int         // -1: universe
    pub node:   u32         // const_decl, var_decl, param, for_head, …
    pub tok:    u32         // the name token
    pub ty:     u32
    pub val:    u32         // compile-time value (constants)
    pub module: int
    pub unit:   int         // module scope: the declaration's unit
    pub aux:    u32         // builtin: id; module_: module index; const fn: function index
}

// A module-scope invocation or InsertDecl (macro.phase.module) is a symbol
// of kind `expand` without a name: resolving it expands it (state 2: done).
// A `#lint` item is one of kind `lint_`: resolving it checks its operand.

// Builtin function ids (Appendix A).
pub B :: enum u8 {
    none_; len; cast; truncate; bitcast; to_any; from_any; any_is; any_id; any_type_name
    unwrap; min; max; abs; add_checked; sub_checked; mul_checked
    size_of; align_of; type_of; type_name; type_id; is_zeroable
    error_name; error_message; panic; old; build_option
    type_info; field_info; member_info; variant_info; param_info; result_info
    static_id; static_key; static_count; static_at
}

BUILTIN_NAMES :: [38]string.{
    "", "len", "cast", "truncate", "bitcast", "to_any", "from_any", "any_is", "any_id", "any_type_name",
    "unwrap", "min", "max", "abs", "add_checked", "sub_checked", "mul_checked",
    "size_of", "align_of", "type_of", "type_name", "type_id", "is_zeroable",
    "error_name", "error_message", "panic", "old", "build_option",
    "type_info", "field_info", "member_info", "variant_info", "param_info", "result_info",
    "static_id", "static_key", "static_count", "static_at",
}

// ---- functions ------------------------------------------------------------

pub F_GENERIC   : u16 : 1      // has $ parameters or is a type function
pub F_TYPEFN    : u16 : 2
pub F_IMPURE_L  : u16 : 8      // locally impure (fn.pure.local)
pub F_IMPURE    : u16 : 16     // impure (fn.pure.transitive)
pub F_QUEUED    : u16 : 32
pub F_DONE      : u16 : 64     // body checked
pub F_FOREIGN   : u16 : 128
pub F_UNSAFE    : u16 : 256
pub F_INST      : u16 : 512     // an instantiation of a generic function (inst = its Inst)
pub F_BUSY      : u16 : 1024    // body being checked
pub F_LOCALGEN  : u16 : 2048    // a block-scope generic (generic.local.scope)
pub F_CTSIG     : u16 : 4096    // a type function, or its signature is compile-time-only (ct.only.fn)
pub F_CTONLY    : u16 : 8192    // compile-time-only (ct.only.fn; set by the fixpoint after all bodies)
pub F_ERRUSE    : u16 : 16384   // the body uses an erroneous declaration (its error is reported in
                                // another unit): never lowered, like a body with errors
pub F_DEFCODE   : u16 : 32768   // code of a definition check (defchk.w): its pseudo-instance, the
                                // functions declared in it and their instantiations; never lowered

pub Func :: struct {
    pub sym:    u32         // the constant naming it (0: an anonymous literal)
    pub file:   int
    pub node:   u32         // the fn_expr node
    pub ty:     u32         // its function type
    pub module: int
    pub flags:  u16
    pub unit:   int         // the unit its body belongs to
    pub params: u32         // first parameter symbol (consecutive), when checked
    pub outer:  int         // enclosing function (-1)
    pub inst:   u32         // F_INST: its instantiation (index into insts)
    pub rty:    u32         // F_INST: the runtime signature (without the $ parameters)
    pub insts:  u32         // F_GENERIC: the first of its instantiations (list through Inst.next)
    pub lo:     u32         // F_GENERIC: first node of its fn_expr subtree
    pub encl:   u32         // F_LOCALGEN: the names of the enclosing scope (start in encl_names)
    pub nencl:  u32
    pub scratch: u32        // F_GENERIC: an annotation set for inference while an instance is active
    pub active: int         // F_GENERIC: instances whose annotations are in the file's arrays
    pub ictx:   u32         // the instantiation whose annotation set holds this function's nodes (0: none)
    pub ebase:  int         // F_BUSY: c.evals.n when its checking started (ct.cycle)
    pub intrin: ir.Intrin   // a function of std the compiler supplies (supplied.w): its intrinsic,
    pub code:   syn.Op      //   or its operation on code values
    pub def:    u8          // F_GENERIC: its definition check (DEF_*, defchk.w)
}

// An instantiation of a generic function or type function (spec §12):
// the bindings of its generic names, its checker function, its own
// annotation set for the generic's nodes lo ..= hi (swapped into the
// file's annotation arrays while it is checked or lowered, `inst_swap`).
pub Inst :: struct {
    pub gen:    int         // the generic function
    pub fn_:    int         // its checker function
    pub args:   u32         // bindings: start in `iargs` of (name, value) pairs
    pub nargs:  int
    pub state:  u8          // IS_SIG, IS_READY, IS_BAD
    pub req_bad: bool       // a compile-time requires clause is false (E0607 at every call)
    pub depth:  int         // instantiation nesting (limit.inst.depth)
    pub lo:     u32
    pub hi:     u32
    pub ty:     []u32
    pub sym:    []u32
    pub val:    []u32
    pub result: u32         // type functions: the resulting type
    pub next:   u32         // next instantiation of the same generic
    pub file:   int
    pub on:     bool        // its annotations are in the file's arrays (inst_enter)
    pub site_file: int      // where it was first needed (the instantiation chain of diagnostics)
    pub site_tok: u32
    pub parent: int         // the instantiation being checked there (-1: none)
    pub prog:   bool        // needed outside instantiations in a file of the program (not the runtime's)
    pub def:    bool        // a definition check's pseudo-instance (defchk.w)
    fail:   u8              // ct.trap.fail: 1 invalid, 2 doomed (0: neither)
    step:   int             //   the step of the fixed point at which it failed (invalid: 0)
    witness: u32            //   doomed: its witness (in Checker.traps)
    quiet:  bool            //   an evaluation reported it
    sigtrap: Captured       // invalid: the trap of its signature or type-function evaluation
    bad_clause: u32         // req_bad: the violated clause (its expression node, in the generic's file)
}

// Instantiation `to` is needed in the signature or body of instantiation
// `from` (Checker.inst_uses; with Inst.prog, which instantiations the
// program reaches: lower.number_types).
pub InstUse :: struct {
    pub from: u32
    pub to:   u32
}


IS_SIG   : u8 : 1      // the signature is being evaluated (generic.inst.cycle)
IS_READY : u8 : 2
IS_BAD   : u8 : 3      // the signature has an error (reported once)

// A compile-time evaluation in progress (ct.cycle).
EvalFrame :: struct {
    rdepth: int         // c.resolving.n when it started
    file:   int
    tok:    u32
    unit:   int
    failed: bool        // E0907 reported for it
}

// The compile-time evaluation interface (implemented by module ct, which
// lowers and interprets; the checker cannot import lower).
pub CtKind :: enum u8 { expr; call; macro; macro_expr }   // macro: a call with failure capture; macro_expr: a call expression (#insert)
pub CtStatus :: enum u8 { ok; trap; steps; need; foreign; whole; refs; incomplete; failed }

pub CtQuery :: struct {
    pub kind:  CtKind
    pub file:  int          // expr: the expression's file and node; macro: the invocation's
    pub node:  u32
    pub ty:    u32          // the result type
    pub fn_:   int          // call: the function and one value per parameter
    pub args:  []u32
    pub steps: i64          // step budget (limit.ct.steps / limit.ct.clause)
    // results
    pub val:   u32          // ok: the value
    pub need:  int          // need: the function whose body must be checked first
    pub efile: int          // foreign, whole: the location of the call
    pub eoff:  int
    pub report: []u8        // trap, steps: the trap report (valid until the next query)
    pub erep:  TrapReport   // trap: the parts of the report (strings valid until the next query)
    // for observers of evaluations (ct.Events)
    pub round: int          // 0, then 1, 2, ... when it runs again after need
    pub at_file: int        // the evaluation's position: an invocation, a #run, a constant, a call
    pub at:    u32
}

pub CtHooks :: struct {
    pub ctx:  any
    pub eval: fn(ctx: any, c: *Checker, q: *CtQuery) -> CtStatus
}

// A call edge for purity (fn.pure.transitive).
Edge :: struct {
    from: int
    to:   int
}

// A use outside compile-time positions of function `to` (a call or a
// function value; -1: a call through a value of a function type whose
// signature is compile-time-only) by function `from` (FROM_TEST: a test
// body), for the compile-time-only fixpoint (ct.only.fn, ct.only.runtime).
CtUse :: struct {
    from: int
    to:   int
    unit: int
    file: int
    tok:  u32
}

FROM_TEST :: -2

// A compile-time value containing function values used at run time by
// function `from` (ct.only.runtime: E0906 if one is compile-time-only).
MatUse :: struct {
    from: int
    val:  u32
    unit: int
    file: int
    tok:  u32
}

// A call that must be pure (contracts and asserts).
PureReq :: struct {
    unit: int
    file: int
    tok:  u32       // first token of the call
    fn_:  int
}

// A direct call with comptime-known arguments whose callee has requires
// clauses (fn.requires.const_args), evaluated after all bodies.
ConstCall :: struct {
    unit:  int
    file:  int
    tok:   u32          // first token of the call
    fn_:   int
    args:  u32          // start in `cargs` (one value per parameter; 0: unknown)
    nvar:  int          // number of listed variadic arguments (-1: spread / not variadic)
    trap:  u32          // a dependent call of an instantiation: its trap (ct.trap.dep; 0: none)
}

// The value of a tag (decl.tag.value) of type ty's declaration (which 0)
// or of its idx-th field, member or variant (which 1, 2, 3); in source
// order.
pub Tag :: struct {
    pub ty:    u32
    pub which: u8
    pub idx:   int
    pub val:   u32
    next:      u32          // the next tag of the same item + 1 (0: none)
}

// ---- units ----------------------------------------------------------------

Unit :: struct {
    file:  int
    pub err: bool   // an error has been recorded
    std:   bool
    soft:  bool     // every error recorded so far leaves the checking intact (soft_code)
    nerr:  int      // the errors reported
    node:  u32      // a declaration's, body's or invocation's node (0: not recorded), for exp_notes
}

// ---- per-file annotations ---------------------------------------------------

pub Ann :: struct {
    pub ty:  []u32      // node -> type (expressions)
    pub sym: []u32      // node -> symbol (names, selections of declarations)
    pub val: []u32      // node -> compile-time value
}

// ---- local scopes -----------------------------------------------------------

Local :: struct {
    name: u32
    sym:  u32
}

Loop :: struct {
    label:     u32      // label name (0: none)
    label_tok: u32
    node:      u32
    infinite:  bool     // `while true`
    broken:    bool     // a break targets it
    defer_lvl: int      // defer depth when the loop was entered
    pend:      int      // FnCtx.pend when the loop was entered
}

// The function (or test) whose body is being checked.
FnCtx :: struct {
    fn_:        int     // function index; -1 for a test body
    ty:         u32     // function type (0 for a test)
    nres:       int
    err_last:   bool    // last result is Error
    locals:     int     // first local of this function in `locals`
    loops:      int     // first loop of this function in `loops`
    defers:     int     // defer nesting depth
    unsafe_lvl: int     // unsafe-context nesting depth
    pure_mode:  int     // > 0 in a contract or assert
    ct:         bool    // a type function or one with a compile-time-only signature (ct.only.body)
    in_test:    bool    // a test body
    in_ensures: bool
    in_old:     bool
    module:     int
    sdead:      bool    // the statements that follow are statically unreachable (stmt.reach.static)
    cond:       int     // > 0: a site here does not must execute (ct.must.exec)
    exited:     bool    //   a statement before it, in its block or an enclosing one, may leave
    ret_must:   bool    // a return of the body must execute (its ensures clauses then do, ct.must.exec)
    body:       u32     // the body's statement list
    jumped:     bool    //   the statement being checked contains return, break, continue or else return
    ord:        int     // the statement ordinal (ct.trap.fail's order key: ordinal, compile-time first, offset)
    tstmt:      u32     // the statement, or excluded operand, whose own evaluation is checked
    tpend:      u32     //   the trap that makes it a trap statement (ct.trap.stmt; 0: none)
    unf:        u32     //   its last unfolded fold (0: none)
    unf_rt:     u32     //   a fold in an expression that reads a run-time local (fold_needed)
    unf_call:   u32     //   a fold in an expression with a call, and no run-time local
    pend:       int     // definition checks: the pending selections (if, switch) around the statement
    pterm:      bool    //   the statement terminates for some binding of them (dc_pend_sel)
}

pub Checker :: struct {
    pub a:  *Allocator          // (the lowerer frees what contains_in adds to its path with it)
    ma:     *Allocator          // messages
    pub prog:   *load.Program
    pub names:  *intern.Interner
    ds:     *diag.Diags
    pub opt:    Options
    pub tt: types.Table
    pub syms:   vec.Vec(Sym)
    scope:  []u32               // module-scope table: symbol ids (0: empty), keyed by (module, name)
    scope_used: int
    pub ann: vec.Vec(Ann)
    pub units:  vec.Vec(Unit)
    pub fns:    vec.Vec(Func)
    jobs:   vec.Vec(int)        // functions whose bodies are to be checked
    pub tests:  vec.Vec(Test)       // the selected tests (test.decl.selected), in (file, location) order
    edges:  vec.Vec(Edge)
    preqs:  vec.Vec(PureReq)
    ctuses: vec.Vec(CtUse)
    matuses: vec.Vec(MatUse)
    ctonly: vec.Vec(u32)        // per type: 0 not known, 1 not compile-time-only, 2 compile-time-only, 3 + d being computed at depth d
    pub info: InfoTypes         // the universe types of type_info (ct.typeinfo)
    ccalls: vec.Vec(ConstCall)
    cargs:  vec.Vec(u32)
    imports: []int              // per file: first index into prog.imports (-1: none) — see import_of
    pub vals:   vec.Vec(Val)
    pub velems: vec.Vec(u32)
    pub vbytes: vec.Vec(u8)
    v_true:  u32
    v_false: u32
    resolving: vec.Vec(u32)     // module/block constants being resolved (cycle detection)
    // the current position
    file:   int
    module: int
    unit:   int
    t:      *ast.Ast
    lx:     *lex.Lexed
    nodes:  []ast.Node          // c.t.nodes, c.lx.toks and the annotations of the current file
    toks:   []lex.Token
    a_ty:   []u32
    a_sym:  []u32
    a_val:  []u32
    fc:     FnCtx
    locals: vec.Vec(Local)
    blocks: vec.Vec(int)        // start of each open block in `locals`
    loops:  vec.Vec(Loop)
    scratch: vec.Vec(u32)
    // well-known names
    n_main:  u32
    pub main_sym: u32           // the root module's `main` symbol (0: none)
    pub main_fn: int            // the function main names (-1: none; entry.main.sig)
    n_blank: u32
    n_system: u32
    n_allocator: u32
    n_nodetail: u32
    n_staticid: u32
    core_nodetail: u32          // the type id of std/core's NoDetail (0 until resolved)
    core_staticid: u32          // the type id of std/core's StaticId (0 until resolved)
    core_system: u32            // the type id of std/core's System (0 until resolved)
    pub statics: vec.Vec(StaticKey)  // the keys of the static registries (ct.registry.def)
    detail_node: u32            // err.detail.where: the last result's type expression node,
    detail_file: int            //   in this file, where Error(D) is permitted
    detail_ty: u32              //   and the detail type found there
    exp_call: u32               // generic.infer.expected: a call with several results
    exp_file: int               //   (node, file) whose positions expect exp_res
    exp_res: []u32              //   (per result; 0: none)
    fit_override: u32           // enum member values: report E0416 at this token instead of E0440
    md:     CkMode              // the checking mode (trap.w: saved by save, reset by enter)
    // the marks of statements for lowering, by (file, node, instantiation):
    // 1 + the trap (add_mark)
    marks:  syn.Map
    traps: vec.Vec(TrapRec)     // the dependent traps of instantiations (trap.w); 0 unused
    bcalls: vec.Vec(BCall)      // the boundary calls of instantiations
    e901:   vec.Vec(BCall)      // the evaluations that reported E0901 (file, node, ann: their expression; tok: at)
    cap: Captured               // the capture's trap (cap_begin, cap_end)
    // nested contexts (see enter)
    loc_floor: int
    blk_floor: int
    loop_floor: int
    encl:   int                 // the local generic being checked (generic.local.scope), -1
    pub encl_names: vec.Vec(u32)
    // generics
    pub insts: vec.Vec(Inst)
    pub iargs: vec.Vec(u32)
    pub inst_uses: vec.Vec(InstUse)
    cur_inst: int               // the instantiation whose body is being checked (-1)
    pub type_inst: vec.Vec(u32) // type -> the type-function instantiation that made it (0)
    // compile-time execution
    evals:  vec.Vec(EvalFrame)
    ccache: vec.Vec(u32)        // constant-call results: (fn, nargs, args…, result) records
    pub times: Times
    pub n_units: int
    pub n_bodies: int
    // code values (spec §24)
    code:   ?*syn.Store         // created on first use
    pub exps: vec.Vec(Exp)      // expansions (macro.w)
    xstack: vec.Vec(XNow)       // the expansions whose code is being checked (exp_notes)
    waits:  vec.Vec(Wait)       // the lookups waiting for expansions (macro.phase.lookup)
    fexps:  []vec.Vec(u32)      // per file: its expansions, in order (their nodes are lo..hi, increasing)
    items:  vec.Vec(u32)        // the items spliced at module scope (Exp.ilo..ihi)
    exp_tab: []u32
    pend:   []int               // per module: its module-scope invocations not yet expanded (macro.phase.lookup)
    pbad:   []bool              // per module: one of them failed (misses are silent, diag.report.cascade)
    npend:  int                 // the sum of pend
    hidden: syn.Map             // hidden declaration (macro.hyg.hidden) → its invocation's symbol
    hidden_names: syn.Map       // a hidden declaration's name → the declaration (w1 expand)
    kpaths: vec.Vec(string)     // the K of module-scope invocations (macro.hyg.hidden; Sym.aux - 1)
    ninv:   []u32               // per module: its module-scope invocations written in program text
    pub tags: vec.Vec(Tag)      // tag values (decl.tag.value)
    tag_first: syn.Map          // an item (tag_key) → its first tag + 1
    orig_nodes: []u32           // per file: its number of nodes before any splice
    // lints (lint.w)
    lints:  vec.Vec(LintUse)
    lrun:   LintRun
    litems: vec.Vec(u32)        // the items of module litems_m: (file, node) pairs
    litems_m: int
    dc:     DefChk              // the definition check in progress (defchk.w)
}

// The store of code values.
pub store :: fn(c: *Checker) -> *syn.Store {
    if s := c.code {
        s.tt = &c.tt
        return s
    }
    s, err := mem.new(c.a, syn.init(c.a, c.prog, c.names, &c.tt))
    if err != ok { panic("out of memory") }
    c.code = s
    return s
}

// ---- entry point --------------------------------------------------------------

// Checks the program (which has no lexical or syntax errors); diagnostics
// go to ds.  The table and annotations stay in c for later phases.
pub check :: fn(p: *load.Program, names: *intern.Interner, ds: *diag.Diags,
                o: Options, a: *Allocator, ma: *Allocator) -> Checker {
    c0 := Checker.{ a = a, ma = ma, prog = p, names = names, ds = ds, opt = o, tt = types.init(a),
        t = &p.files.items[0].parsed.tree, lx = &p.files.items[0].lexed }
    run(&c0)
    return c0
}

run :: fn(c: *Checker) {
    a := c.a
    p := c.prog
    names := c.names
    c.scope = vec.make(u32, a, 4096)
    vec.push(&c.syms, a, Sym.{})
    vec.push(&c.units, a, Unit.{ file = -1 })
    vec.push(&c.vals, a, Val.{})
    vec.push(&c.vals, a, Val.{ kind = .defer_ })
    vec.push(&c.velems, a, 0)
    c.v_false = new_val(c, Val.{ kind = .int_, ty = T_BOOL, bits = 0 })
    c.v_true = new_val(c, Val.{ kind = .int_, ty = T_BOOL, bits = 1 })
    c.n_main = intern.intern_string(names, "main")
    c.n_blank = intern.intern_string(names, "_")
    c.n_system = intern.intern_string(names, "System")
    c.n_allocator = intern.intern_string(names, "Allocator")
    c.n_nodetail = intern.intern_string(names, "NoDetail")
    c.n_staticid = intern.intern_string(names, "StaticId")
    c.detail_file = -1
    c.exp_file = -1
    c.main_fn = -1
    c.fc = FnCtx.{ fn_ = -1 }
    c.file = -1
    c.encl = -1
    c.cur_inst = -1
    vec.push(&c.insts, a, Inst.{ gen = -1, fn_ = -1 })
    vec.push(&c.traps, a, TrapRec.{})
    c.orig_nodes = vec.make(u32, a, p.files.n)
    c.fexps = vec.make(vec.Vec(u32), a, p.files.n)
    c.litems_m = -1
    for i in 0..p.files.n {
        f := &p.files.items[i]
        n := f.parsed.tree.nodes.n
        c.orig_nodes[i] = cast(u32, n)
        vec.push(&c.ann, a, Ann.{ ty = vec.make(u32, a, n), sym = vec.make(u32, a, n), val = vec.make(u32, a, n) })
    }
    c.imports = vec.make(int, a, p.files.n + 1)
    for i in 0..len(c.imports) { c.imports[i] = -1 }
    for i in 0..p.imports.n {
        fi := p.imports.items[i].file
        if c.imports[fi] < 0 { c.imports[fi] = i }
    }
    c.pend = vec.make(int, a, p.modules.n)
    c.pbad = vec.make(bool, a, p.modules.n)
    c.ninv = vec.make(u32, a, p.modules.n)
    c.hidden = syn.map_init(a)
    c.marks = syn.map_init(a)
    c.hidden_names = syn.map_init(a)
    c.tag_first = syn.map_init(a)
    declare_universe(c)
    for m in 0..p.modules.n { declare_module(c, m) }
    // the universe aliases System and Allocator (core.system.def)
    alias_core(c)
    test_headers(c)
    t0 := now(c)
    // module-scope declarations, in module and file order
    for fi in 0..p.files.n { resolve_file(c, fi) }
    // every module-scope expansion is done: the files' item lists
    for fi in 0..p.files.n { file_items(c, fi) }
    t1 := now(c)
    // function and test bodies (instantiations queue more jobs)
    k := run_jobs(c, 0)
    for t in vec.view(&c.tests) { check_test_body(c, t.file, t.decl) }
    k = run_jobs(c, k)
    // the generics that no instantiation body has checked yet
    k = def_checks(c, k)
    t2 := now(c)
    purity(c)
    const_calls(c)
    k = run_jobs(c, k)
    // again after purity and const_calls, whose jobs may declare generics
    // that have no definition check yet
    k = def_checks(c, k)
    doomed(c)
    check_main(c)
    ct_only_fixpoint(c)
    rt_tags(c)
    clear_generic_ranges(c)
    run_lints(c)
    c.times = Times.{ decls = t1 - t0, bodies = t2 - t1, rest = now(c) - t2 }
}

// err.trace.runtime: a function of the runtime's modules (std/rt,
// std/rt/report) with an Error result that is pub or whose value is taken
// names the capability member it implements with `#tag
// rt.implements("Type.member")`, a member of std/core of its type (E0427).
rt_tags :: fn(c: *Checker) {
    p := c.prog
    if module_type(c, module_at(c, "std/rt/report"), "Implements") == 0 { return }
    taken := vec.make(bool, c.a, c.fns.n)
    defer vec.free_slice(c.a, taken)
    for fi in 0..p.files.n {
        if !runtime_module(c, p.files.items[fi].module) || fi >= c.ann.n { continue }
        nodes := p.files.items[fi].parsed.tree.nodes.items
        an := c.ann.items[fi]
        callee := vec.make(bool, c.a, len(nodes))
        defer vec.free_slice(c.a, callee)
        for n in 0..len(nodes) {
            if nodes[n].kind == .call { callee[cast(int, nodes[n].a)] = true }
        }
        for n in 0..len(nodes) {
            k := nodes[n].kind
            if k != .ident && k != .select || callee[n] || n >= len(an.val) { continue }
            v := an.val[n]
            if !known(v) && n < len(an.sym) && an.sym[n] != 0 { v = c.syms.items[an.sym[n]].val }
            if known(v) && c.vals.items[v].kind == .fn_ { taken[cast(int, c.vals.items[v].bits)] = true }
        }
    }
    for fi in 0..c.fns.n {
        f := c.fns.items[fi]
        if f.sym == 0 || f.outer >= 0 || f.flags & F_GENERIC != 0 || !runtime_module(c, f.module) { continue }
        if f.ty == 0 || types.is_absorbing(&c.tt, f.ty) || types.kind(&c.tt, f.ty) != .func { continue }
        nr := types.nresults(&c.tt, f.ty)
        if nr == 0 || types.result(&c.tt, f.ty, nr - 1) != types.T_ERROR { continue }
        sy := c.syms.items[f.sym]
        if sy.flags & S_PUB == 0 && !taken[fi] { continue }
        sv := save(c)
        set_file(c, sy.file)
        name, tagged := implements_of(c, f.sym)
        if !tagged {
            err(c, 427, sy.tok, "a function of the runtime that returns an Error and is pub or used as a value needs #tag implements(\"Type.member\"), the capability member it implements")
        } else if !member_of(c, name, f.ty) {
            err(c, 427, sy.tok, "the member that #tag implements names must be a field of a capability type of std/core with this function's type")
        }
        restore(c, sv)
    }
}

// Is module m one of the runtime's (std.src.runtime: std/rt, std/rt/report)?
pub runtime_module :: fn(c: *Checker, m: int) -> bool {
    if m < 0 { return false }
    pt := c.prog.modules.items[m].path
    return pt == "std/rt" || pt == "std/rt/report"
}

// The module with path p (-1: not loaded).
pub module_at :: fn(c: *Checker, p: string) -> int {
    for i in 0..c.prog.modules.n {
        if c.prog.modules.items[i].path == p { return i }
    }
    return -1
}

// The "Type.member" that function symbol s names with `#tag
// rt.implements` (err.trace.runtime), and whether it has the tag.
pub implements_of :: fn(c: *Checker, s: u32) -> (string, bool) {
    it := module_type(c, module_at(c, "std/rt/report"), "Implements")
    if s == 0 || it == 0 { return "", false }
    v := tag_find(c, s, 0, 0, it)
    if v == 0 { return "", false }
    x := c.vals.items[v]
    name := ""
    if x.kind == .agg && x.b >= 1 {
        unsafe { name, _ = str.view_bytes(val_str(c, c.velems.items[cast(int, x.a)])) }
    }
    return name, true
}

// The capability member name ("Fs.open") of std/core: its struct type and
// the field's index (-1: no such member).
pub core_member :: fn(c: *Checker, name: string) -> (u32, int) {
    dot := -1
    for i in 0..len(name) {
        if name[i] == '.' { dot = i }
    }
    if dot < 0 { return 0, -1 }
    ct := module_type(c, c.prog.core, name[..dot])
    if ct == 0 || types.kind(&c.tt, types.base(&c.tt, ct)) != .struct_t { return 0, -1 }
    return ct, types.find_field(&c.tt, types.base(&c.tt, ct), intern.intern_string(c.names, name[dot + 1..]))
}

// Is name a member of a std/core struct whose type is (the base of) t?
member_of :: fn(c: *Checker, name: string, t: u32) -> bool {
    ct, i := core_member(c, name)
    if i < 0 { return false }
    ft := types.field(&c.tt, types.base(&c.tt, ct), i).ty
    if types.kind(&c.tt, types.base(&c.tt, ft)) == .opt { ft = types.get(&c.tt, types.base(&c.tt, ft)).elem }
    return types.base(&c.tt, ft) == types.base(&c.tt, t)
}

// Checks the queued bodies from job k on; returns the new end.
run_jobs :: fn(c: *Checker, k0: int) -> int {
    k := k0
    while k < c.jobs.n {
        check_body(c, c.jobs.items[k])
        k += 1
    }
    return k
}

now :: fn(c: *Checker) -> i64 {
    if k := c.opt.clock { return k.monotonic(k.data) }
    return 0
}

pub release :: fn(c: *Checker) {
    a := c.a
    vec.free(&c.exps, a)
    vec.free_slice(a, c.exp_tab)
    vec.free_slice(a, c.pend)
    vec.free_slice(a, c.pbad)
    vec.free_slice(a, c.ninv)
    syn.map_release(&c.hidden, a)
    syn.map_release(&c.marks, a)
    syn.map_release(&c.hidden_names, a)
    vec.free(&c.kpaths, a)
    vec.free(&c.tags, a)
    syn.map_release(&c.tag_first, a)
    vec.free(&c.statics, a)
    vec.free_slice(a, c.orig_nodes)
    for i in 0..len(c.fexps) { vec.free(&c.fexps[i], a) }
    vec.free_slice(a, c.fexps)
    vec.free(&c.items, a)
    vec.free(&c.xstack, a)
    vec.free(&c.waits, a)
    vec.free(&c.lints, a)
    vec.free(&c.litems, a)
    if s := c.code {
        syn.release(s)
        mem.free(a, s)
        c.code = none
    }
    for i in 0..c.ann.n {
        vec.free_slice(a, c.ann.items[i].ty)
        vec.free_slice(a, c.ann.items[i].sym)
        vec.free_slice(a, c.ann.items[i].val)
    }
    vec.free(&c.ann, a)
    types.release(&c.tt)
    vec.free(&c.syms, a)
    vec.free_slice(a, c.scope)
    vec.free(&c.units, a)
    vec.free(&c.fns, a)
    vec.free(&c.jobs, a)
    vec.free(&c.tests, a)
    vec.free(&c.edges, a)
    vec.free(&c.ctuses, a)
    vec.free(&c.matuses, a)
    vec.free(&c.ctonly, a)
    vec.free(&c.preqs, a)
    vec.free(&c.ccalls, a)
    vec.free(&c.cargs, a)
    vec.free_slice(a, c.imports)
    vec.free(&c.vals, a)
    vec.free(&c.velems, a)
    vec.free(&c.vbytes, a)
    vec.free(&c.resolving, a)
    vec.free(&c.locals, a)
    vec.free(&c.blocks, a)
    vec.free(&c.loops, a)
    vec.free(&c.scratch, a)
}

// ---- position and diagnostics ---------------------------------------------------

// Makes file f the current one (its tree, tokens and module).
set_file :: fn(c: *Checker, f: int) {
    c.file = f
    fl := &c.prog.files.items[f]
    c.t = &fl.parsed.tree
    c.lx = &fl.lexed
    c.module = fl.module
    // the hot arrays of the file, cached (one indirection less per access)
    c.nodes = vec.view(&fl.parsed.tree.nodes)
    c.toks = vec.view(&fl.lexed.toks)
    an := c.ann.items[f]
    c.a_ty = an.ty
    c.a_sym = an.sym
    c.a_val = an.val
}

new_unit :: fn(c: *Checker, f: int) -> int {
    m := c.prog.files.items[f].module
    vec.push(&c.units, c.a, Unit.{ file = f, std = c.prog.modules.items[m].std })
    c.n_units += 1
    return c.units.n - 1
}

node :: fn(c: *Checker, n: u32) -> ast.Node { return c.nodes[n] }

tok_pos :: fn(c: *Checker, t: u32) -> int { return cast(int, c.toks[t].pos) }

tok_name :: fn(c: *Checker, t: u32) -> u32 { return c.toks[t].aux }

first_tok :: fn(c: *Checker, n: u32) -> u32 { return ast.first_token(c.t, n) }

name_str :: fn(c: *Checker, id: u32) -> string { return intern.name(c.names, id) }

// Records error `code` at token t of the current file, unless the current
// unit already has one (diag.report.per_unit).
err :: fn(c: *Checker, code: int, t: u32, msg: string) { _ = err_added(c, code, t, msg) }

// The same; returns whether the error was recorded.
err_added :: fn(c: *Checker, code: int, t: u32, msg: string) -> bool {
    // (also under a pending selection of a definition check, which some
    // binding does not select: generic.def.select)
    if (c.md.dead > 0 || dc_active(c) && c.fc.pend > 0) && dead_silent(code) { return false }
    u := &c.units.items[c.unit]
    // after errors that cannot cascade (soft_code), the unit's later errors
    // are reported too, up to MAX_UNIT_ERRORS (diag.report.soft)
    if u.err && (!u.soft || u.nerr >= MAX_UNIT_ERRORS) { return false }
    u.soft = (!u.err || u.soft) && soft_code(code)
    u.err = true
    u.nerr += 1
    m := msg
    if c.cur_inst > 0 { m = inst_chain(c, msg) }
    diag.add(c.ds, c.a, c.file, tok_pos(c, t), code, m)
    if c.exps.n > 0 || code == 907 && c.waits.n > 0 { diag.set_notes(c.ds, exp_notes(c, c.file, t)) }
    return true
}

MAX_UNIT_ERRORS :: 10

// stmt.reach.static: in statically unreachable code of a non-generic body
// (and under a pending selection, generic.def.select) a trapping fold or
// evaluation and a violated clause are not reported
// (the construct absorbs without further errors).
dead_silent :: fn(code: int) -> bool {
    switch code {
    case 441, 442, 443, 444, 607, 608, 901: return true
    else: return false
    }
}

// Is an error with this code one after which the unit's checking is
// unaffected: every name declared and every type known? (The list is
// spec diag.report.soft.)
soft_code :: fn(code: int) -> bool {
    switch code {
    case 501, 502, 516, 527, 608, 612: return true
    else: return false
    }
}

// The same at node n's first token.
err_at :: fn(c: *Checker, code: int, n: u32, msg: string) { err(c, code, first_tok(c, n), msg) }

// A message "PREFIX 'NAME' SUFFIX".
msg_name :: fn(c: *Checker, prefix: string, id: u32, suffix: string) -> string {
    b := str.builder(c.ma)
    _ = str.append(&b, prefix)
    if len(prefix) > 0 { _ = str.append(&b, " ") }
    _ = str.append(&b, "'")
    _ = str.append(&b, name_str(c, id))
    _ = str.append(&b, "'")
    _ = str.append(&b, suffix)
    return str.finish(&b)
}

// A message with a type name: "PREFIX T SUFFIX".
msg_type :: fn(c: *Checker, prefix: string, t: u32, suffix: string) -> string {
    b := str.builder(c.ma)
    _ = str.append(&b, prefix)
    _ = str.append(&b, " ")
    types.write_name(&c.tt, t, &b)
    _ = str.append(&b, suffix)
    return str.finish(&b)
}

msg_types :: fn(c: *Checker, prefix: string, t1: u32, mid: string, t2: u32) -> string {
    b := str.builder(c.ma)
    _ = str.append(&b, prefix)
    _ = str.append(&b, " ")
    types.write_name(&c.tt, t1, &b)
    _ = str.append(&b, mid)
    types.write_name(&c.tt, t2, &b)
    return str.finish(&b)
}

// ---- symbols and scopes ------------------------------------------------------------

new_sym :: fn(c: *Checker, s: Sym) -> u32 {
    vec.push(&c.syms, c.a, s)
    return cast(u32, c.syms.n - 1)
}

sym :: fn(c: *Checker, s: u32) -> *Sym { return &c.syms.items[s] }

scope_hash :: fn(m: int, name: u32) -> u32 {
    return ((cast(u32, m + 1) *% 0x9E3779B1) ^ name) *% 0x85EBCA6B
}

// The module-scope symbol `name` of module m (m = -1: the universe), or 0.
scope_find :: fn(c: *Checker, m: int, name: u32) -> u32 {
    mask := len(c.scope) - 1
    i := cast(int, scope_hash(m, name)) & mask
    while true {
        s := c.scope[i]
        if s == 0 { return 0 }
        sy := &c.syms.items[s]
        if sy.name == name && sy.module == m { return s }
        i = (i + 1) & mask
    }
}

scope_add :: fn(c: *Checker, s: u32) {
    sy := c.syms.items[s]
    mask := len(c.scope) - 1
    i := cast(int, scope_hash(sy.module, sy.name)) & mask
    while c.scope[i] != 0 { i = (i + 1) & mask }
    c.scope[i] = s
    c.scope_used += 1
    if c.scope_used * 2 > len(c.scope) {
        old := c.scope
        c.scope = vec.make(u32, c.a, 2 * len(old))
        c.scope_used = 0
        for x in old {
            if x != 0 { scope_add(c, x) }
        }
        vec.free_slice(c.a, old)
    }
}

// Replaces symbol old by new in the module-scope table.
scope_replace :: fn(c: *Checker, old: u32, new: u32) {
    for i in 0..len(c.scope) {
        if c.scope[i] == old { c.scope[i] = new }
    }
}

UNIVERSE_TYPES :: [21]string.{
    "bool", "i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64", "f32", "f64", "rune", "string",
    "Error", "rawptr", "any", "type", "int", "uint", "bytes", "code",
}
UNIVERSE_TYPE_IDS :: [21]u32.{ 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 7, 11, 24, 25 }

declare_universe :: fn(c: *Checker) {
    for i in 0..len(UNIVERSE_TYPES) { universe_type(c, UNIVERSE_TYPES[i], UNIVERSE_TYPE_IDS[i]) }
    declare_info(c)
    s2 := new_sym(c, Sym.{ kind = .ok_, state = 2, name = intern.intern_string(c.names, "ok"), file = -1,
        module = -1, ty = T_ERROR, val = new_val(c, Val.{ kind = .err_, ty = T_ERROR }) })
    scope_add(c, s2)
    for i in 1..len(BUILTIN_NAMES) {
        s := new_sym(c, Sym.{ kind = .builtin, state = 2, name = intern.intern_string(c.names, BUILTIN_NAMES[i]),
            file = -1, module = -1, aux = cast(u32, i) })
        scope_add(c, s)
    }
}

universe_type :: fn(c: *Checker, name: string, t: u32) {
    s := new_sym(c, Sym.{ kind = .type_, state = 2, name = intern.intern_string(c.names, name), file = -1, module = -1,
        ty = T_TYPE, val = type_val(c, t) })
    scope_add(c, s)
}

// The universe types of type introspection (ct.typeinfo); all their
// fields are pub.
pub InfoTypes :: struct {
    pub type_info: u32      // TypeInfo
    pub field:     u32      // FieldInfo
    pub member:    u32      // MemberInfo
    pub variant:   u32      // VariantInfo
}

declare_info :: fn(c: *Checker) {
    n1 := [2]string.{ "signed", "bits" }
    t1 := [2]u32.{ T_BOOL, T_INT }
    ii := info_struct(c, "IntInfo", n1[..], t1[..])
    n2 := [2]string.{ "len", "elem" }
    t2 := [2]u32.{ T_INT, T_TYPE }
    ai := info_struct(c, "ArrayInfo", n2[..], t2[..])
    n3 := [2]string.{ "backing", "members" }
    t3 := [2]u32.{ T_TYPE, T_INT }
    ei := info_struct(c, "EnumInfo", n3[..], t3[..])
    n4 := [5]string.{ "params", "results", "detail", "is_unsafe", "variadic" }
    t4 := [5]u32.{ T_INT, T_INT, T_TYPE, T_BOOL, T_BOOL }
    fi := info_struct(c, "FnInfo", n4[..], t4[..])
    n5 := [4]string.{ "name", "type", "offset", "is_pub" }
    t5 := [4]u32.{ T_STRING, T_TYPE, T_INT, T_BOOL }
    c.info.field = info_struct(c, "FieldInfo", n5[..], t5[..])
    n6 := [2]string.{ "name", "pattern" }
    t6 := [2]u32.{ T_STRING, types.T_U64 }
    c.info.member = info_struct(c, "MemberInfo", n6[..], t6[..])
    n7 := [3]string.{ "name", "has_payload", "payload" }
    t7 := [3]u32.{ T_STRING, T_BOOL, T_TYPE }
    c.info.variant = info_struct(c, "VariantInfo", n7[..], t7[..])
    // TypeInfo: payloads by variant (types.Info)
    pl: [20]u32
    pl[cast(int, types.Info.integer)] = ii
    pl[cast(int, types.Info.float)] = T_INT
    pl[cast(int, types.Info.array)] = ai
    pl[cast(int, types.Info.enumeration)] = ei
    pl[cast(int, types.Info.function)] = fi
    pl[cast(int, types.Info.record)] = T_INT
    pl[cast(int, types.Info.tagged)] = T_INT
    for k in [4]types.Info.{ .slice, .pointer, .optional, .distinct_type } { pl[cast(int, k)] = T_TYPE }
    t := types.nominal(&c.tt, .union_t, -1, "TypeInfo")
    vs: vec.Vec(types.Variant)
    defer vec.free(&vs, c.a)
    for i in 0..len(types.INFO_VARIANTS) {
        vec.push(&vs, c.a, types.Variant.{ name = intern.intern_string(c.names, types.INFO_VARIANTS[i]), ty = pl[i] })
    }
    types.define_union(&c.tt, t, vec.view(&vs))
    culprit: u32 = 0
    _ = types.layout(&c.tt, t, &culprit)
    universe_type(c, "TypeInfo", t)
    c.info.type_info = t
}

info_struct :: fn(c: *Checker, name: string, names: []string, tys: []u32) -> u32 {
    t := types.nominal(&c.tt, .struct_t, -1, name)
    fs: vec.Vec(types.Field)
    defer vec.free(&fs, c.a)
    for i in 0..len(names) {
        vec.push(&fs, c.a, types.Field.{ name = intern.intern_string(c.names, names[i]), ty = tys[i], is_pub = true })
    }
    types.define_struct(&c.tt, t, vec.view(&fs))
    culprit: u32 = 0
    _ = types.layout(&c.tt, t, &culprit)
    universe_type(c, name, t)
    return t
}

// System and Allocator in the universe are std/core's declarations.
alias_core :: fn(c: *Checker) {
    m := c.prog.core
    if m < 0 { return }
    for nm in [4]u32.{ c.n_system, c.n_allocator, c.n_nodetail, c.n_staticid } {
        s := scope_find(c, m, nm)
        if s == 0 { continue }
        u := new_sym(c, Sym.{ kind = .const_, state = 0, name = nm, file = -1, module = -1, aux = s })
        scope_add(c, u)
    }
}

// Declares the module-scope names of module m (decl.unique.module,
// decl.unique.universe) and its tests (test.decl.unique).
declare_module :: fn(c: *Checker, m: int) {
    md := c.prog.modules.items[m]
    for fi in md.first..md.first + md.count {
        set_file(c, fi)
        root := c.t.nodes.items[c.t.root]
        for d in ast.list_items(c.t, root.a) {
            nd := node(c, d)
            if nd.kind == .const_decl {
                declare_top(c, fi, m, d, nd)
            } else if nd.kind == .test_decl && test_selected(c, m) {
                declare_test(c, fi, m, d, nd, tok_pos(c, nd.tok))
            } else if nd.kind == .macro_call || nd.kind == .insert {
                c.ninv[m] += 1
                b := str.builder(c.ma)
                _ = str.append_int(&b, cast(i64, c.ninv[m]))
                declare_invocation(c, fi, m, d, nd, str.finish(&b))
            } else if nd.kind == .lint_decl {
                declare_lint(c, fi, m, d, nd)
            }
        }
    }
}

// A module-scope invocation or InsertDecl: a unit of the declaration
// phase; k is its K (macro.hyg.hidden).
declare_invocation :: fn(c: *Checker, fi: int, m: int, d: u32, nd: ast.Node, k: string) {
    u := new_unit(c, fi)
    c.units.items[u].node = d
    vec.push(&c.kpaths, c.a, k)
    s := new_sym(c, Sym.{ kind = .expand, file = fi, node = d, tok = nd.tok, module = m, unit = u, aux = cast(u32, c.kpaths.n) })
    c.ann.items[fi].sym[d] = s
    c.pend[m] += 1
    c.npend += 1
}

declare_top :: fn(c: *Checker, fi: int, m: int, d: u32, nd: ast.Node) {
    name := tok_name(c, nd.tok)
    u := new_unit(c, fi)
    flags: u16 = 0
    if nd.flags & ast.PUB != 0 { flags |= S_PUB }
    s := new_sym(c, Sym.{ kind = .const_, name = name, file = fi, node = d, tok = nd.tok, module = m, unit = u, flags = flags })
    c.ann.items[fi].sym[d] = s
    if name == c.n_blank { return }
    prev := scope_find(c, m, name)
    c.unit = u
    if prev != 0 && same_import(c, prev, fi, nd) {
        // decl.unique.import: another file's identical import; the name
        // denotes the first one, and this one is checked like it
        return
    }
    if prev != 0 {
        err(c, 302, nd.tok, msg_name(c, "", name, " is already declared in this module"))
        c.syms.items[s].flags |= S_ERR
        return
    }
    is_std_core := c.prog.modules.items[m].path == "std/core" &&
        (name == c.n_system || name == c.n_allocator || name == c.n_nodetail || name == c.n_staticid)
    is_std_c := c.prog.modules.items[m].path == "std/c"
    if !is_std_core && !is_std_c && scope_find(c, -1, name) != 0 {
        err(c, 303, nd.tok, msg_name(c, "", name, " is a predeclared name"))
        c.syms.items[s].flags |= S_ERR
    }
    scope_add(c, s)
}

// Is the declaration nd of file fi an import of the same path, with the
// same `pub`, as module-scope symbol prev in another file
// (decl.unique.import)?
same_import :: fn(c: *Checker, prev: u32, fi: int, nd: ast.Node) -> bool {
    ps := c.syms.items[prev]
    if ps.file < 0 || ps.file == fi || ps.kind != .const_ { return false }
    pf := &c.prog.files.items[ps.file]
    pd := pf.parsed.tree.nodes.items[ps.node]
    if pd.kind != .const_decl || pd.flags & ast.PUB != nd.flags & ast.PUB || pd.a != 0 || nd.a != 0 { return false }
    pv := pf.parsed.tree.nodes.items[pd.b]
    v := c.t.nodes.items[nd.b]
    if pv.kind != .import_expr || v.kind != .import_expr { return false }
    return lex.string_value(&pf.lexed, pv.a) == lex.string_value(c.lx, v.a)
}

// test.decl.selected: the tests of the root module, and with --all those
// of every project module; the others are parsed only (not units).
test_selected :: fn(c: *Checker, m: int) -> bool {
    return m == 0 || c.opt.all_tests && !c.prog.modules.items[m].std
}

// Declares test d located at byte offset at (test.run.select: the tests
// are kept in (file, location) order; a generated test is located at its
// invocation, macro.phase.module).  Returns its index.
declare_test :: fn(c: *Checker, fi: int, m: int, d: u32, nd: ast.Node, at: int) -> int {
    u := new_unit(c, fi)
    c.unit = u
    name := lex.string_value(c.lx, nd.tok)
    for i in 0..c.tests.n {
        tf := c.tests.items[i].file
        if c.prog.files.items[tf].module != m { continue }
        ot := c.prog.files.items[tf].parsed.tree.nodes.items[c.tests.items[i].decl].tok
        if lex.string_value(&c.prog.files.items[tf].lexed, ot) == name {
            err(c, 4, nd.tok, "a test with this name already exists in the module")
        }
    }
    j := c.tests.n
    while j > 0 && (c.tests.items[j - 1].file > fi || c.tests.items[j - 1].file == fi && c.tests.items[j - 1].at > at) { j -= 1 }
    vec.push(&c.tests, c.a, Test.{})
    k := c.tests.n - 1
    while k > j {
        c.tests.items[k] = c.tests.items[k - 1]
        k -= 1
    }
    c.tests.items[j] = Test.{ decl = d, file = fi, unit = u, at = at }
    return j
}

// A selected test: its declaration in file, its unit, and its location
// (byte offset; a generated one's is its invocation's).
pub Test :: struct {
    pub decl: u32
    pub file: int
    unit:     int
    at:       int
}

// test.decl.param: the parameter must be *System (after the universe
// aliases of std/core exist).
test_headers :: fn(c: *Checker) {
    for i in 0..c.tests.n { test_header(c, i) }
}

test_header :: fn(c: *Checker, i: int) {
    set_file(c, c.tests.items[i].file)
    c.unit = c.tests.items[i].unit
    nd := node(c, c.tests.items[i].decl)
    if nd.a == 0 { return }
    pn := node(c, nd.a)
    t := type_expr(c, pn.a)
    if !types.is_absorbing(&c.tt, t) && !is_system_ptr(c, t) {
        err(c, 5, pn.tok, "a test's parameter must have type *System")
    }
}

is_system_ptr :: fn(c: *Checker, t: u32) -> bool {
    if types.kind(&c.tt, t) != .ptr { return false }
    return types.get(&c.tt, t).elem == system_type(c)
}

// std/core's System type (0 if unavailable).
system_type :: fn(c: *Checker) -> u32 { return core_type(c, c.n_system, &c.core_system) }

// std/core's NoDetail type (spec §10.5; 0 if unavailable).
pub nodetail_type :: fn(c: *Checker) -> u32 { return core_type(c, c.n_nodetail, &c.core_nodetail) }

// The type declared at module scope of module m as `name` (0: none, or
// not yet resolved).
pub module_type :: fn(c: *Checker, m: int, name: string) -> u32 {
    if m < 0 { return 0 }
    s := scope_find(c, m, intern.intern_string(c.names, name))
    if s == 0 { return 0 }
    sy := c.syms.items[s]
    if !known(sy.val) || c.vals.items[sy.val].kind != .type_ { return 0 }
    return cast(u32, c.vals.items[sy.val].bits)
}

// std/core's StaticId type (spec §13.11; 0 if unavailable).
pub staticid_type :: fn(c: *Checker) -> u32 { return core_type(c, c.n_staticid, &c.core_staticid) }

// The type std/core declares under name, kept in cache once found (0 if
// std/core or the declaration is unavailable, or not a type).
core_type :: fn(c: *Checker, name: u32, cache: *u32) -> u32 {
    if cache.* != 0 { return cache.* }
    if c.prog.core < 0 { return 0 }
    s := scope_find(c, c.prog.core, name)
    if s == 0 { return 0 }
    sv := save(c)
    resolve(c, s)
    restore(c, sv)
    sy := c.syms.items[s]
    if !known(sy.val) || c.vals.items[sy.val].kind != .type_ { return 0 }
    cache.* = cast(u32, c.vals.items[sy.val].bits)
    return cache.*
}

// ---- static registries (spec §13.11) ----------------------------------------------------------

// A key of a static registry: the registry type, the key (a string
// value), and the id assigned after checking (assign_static_ids; 0 until
// then).
pub StaticKey :: struct {
    pub reg: u32
    pub key: u32
    pub id:  u32
}

// The index in c.statics of the key (string value) v of registry r, added
// if new and add is set (-1 if absent).
pub static_entry :: fn(c: *Checker, r: u32, v: u32, add: bool) -> int {
    k := val_str(c, v)
    for i in 0..c.statics.n {
        e := c.statics.items[i]
        if e.reg == r && bytes_eq(val_str(c, e.key), k) { return i }
    }
    if !add { return -1 }
    vec.push(&c.statics, c.a, StaticKey.{ reg = r, key = v })
    return c.statics.n - 1
}

// The key of entry i of c.statics.
pub static_key_text :: fn(c: *Checker, i: int) -> []u8 { return val_str(c, c.statics.items[i].key) }

// Assigns the ids of the registry keys after checking (ct.registry.order):
// 1… in the order of (registry type, key bytes), so that the keys of one
// registry have consecutive ids in byte-wise order.
pub assign_static_ids :: fn(c: *Checker) {
    n := c.statics.n
    if n == 0 || c.statics.items[0].id != 0 { return }
    ks := vec.make(Keyed, c.a, n)
    defer vec.free_slice(c.a, ks)
    for i in 0..n { ks[i] = Keyed.{ reg = c.statics.items[i].reg, key = val_str(c, c.statics.items[i].key), i = i } }
    sort.sort(ks, static_less)
    for i in 0..n { c.statics.items[ks[i].i].id = cast(u32, i + 1) }
}

// A registry key for sorting: registry type, key bytes, index in c.statics.
Keyed :: struct {
    reg: u32
    key: []u8
    i:   int
}

static_less :: fn(x: Keyed, y: Keyed) -> bool {
    if x.reg != y.reg { return x.reg < y.reg }
    for i in 0..min(len(x.key), len(y.key)) {
        if x.key[i] != y.key[i] { return x.key[i] < y.key[i] }
    }
    return len(x.key) < len(y.key)
}

// The number of keys of registry r and the id before its first (after
// assign_static_ids).
pub static_range :: fn(c: *Checker, r: u32) -> (int, u32) {
    n := 0
    base: u32 = 0xFFFF_FFFF
    for e in vec.view(&c.statics) {
        if e.reg == r {
            n += 1
            if e.id - 1 < base { base = e.id - 1 }
        }
    }
    if n == 0 { base = 0 }
    return n, base
}

// The detail type of function type ft if it is an error function (its
// last result is Error; err.detail.form), else 0.
pub fn_detail :: fn(c: *Checker, ft: u32) -> u32 {
    if ft == 0 || types.is_absorbing(&c.tt, ft) || types.kind(&c.tt, ft) != .func { return 0 }
    nr := types.nresults(&c.tt, ft)
    if nr == 0 || types.result(&c.tt, ft, nr - 1) != T_ERROR { return 0 }
    d := types.detail(&c.tt, ft)
    if d != 0 { return d }
    return nodetail_type(c)
}

// The context saved around a nested resolution, body check or
// instantiation.  Nested contexts push their locals, blocks and loops on
// top of the interrupted ones and hide them with floors (loc_floor,
// blk_floor, loop_floor), so the interrupted context is intact afterwards.
Saved :: struct {
    file:   int
    unit:   int
    fc:     FnCtx
    nlocals: int
    nblocks: int
    nloops:  int
    loc_floor: int
    blk_floor: int
    loop_floor: int
    encl:   int
    inst:   int
    md:     CkMode
}

save :: fn(c: *Checker) -> Saved {
    return Saved.{ file = c.file, unit = c.unit, fc = c.fc, nlocals = c.locals.n, nblocks = c.blocks.n, nloops = c.loops.n,
        loc_floor = c.loc_floor, blk_floor = c.blk_floor, loop_floor = c.loop_floor, encl = c.encl, inst = c.cur_inst,
        md = c.md }
}

restore :: fn(c: *Checker, s: Saved) {
    if s.file >= 0 { set_file(c, s.file) } else { c.file = -1 }
    c.unit = s.unit
    c.fc = s.fc
    c.locals.n = s.nlocals
    c.blocks.n = s.nblocks
    c.loops.n = s.nloops
    c.loc_floor = s.loc_floor
    c.blk_floor = s.blk_floor
    c.loop_floor = s.loop_floor
    c.encl = s.encl
    c.cur_inst = s.inst
    c.md = s.md
}

// Saves the context and starts a fresh one in file f, unit u, module m (no
// visible locals, outside any function).
enter :: fn(c: *Checker, f: int, u: int, m: int) -> Saved {
    sv := save(c)
    if f >= 0 { set_file(c, f) }
    c.unit = u
    c.loc_floor = c.locals.n
    c.blk_floor = c.blocks.n
    c.loop_floor = c.loops.n
    c.fc = FnCtx.{ fn_ = -1, module = m, locals = c.locals.n, loops = c.loops.n }
    c.encl = -1
    c.cur_inst = -1
    c.md = CkMode.{}
    return sv
}

// ---- module-scope declarations --------------------------------------------------------

// Resolves the module-scope declarations of file fi in order, and
// expands its invocations (whose declarations follow them in the file's
// list, macro.phase.module).
resolve_file :: fn(c: *Checker, fi: int) {
    set_file(c, fi)
    _ = walk_items(c, fi, 0, -1, -1)
}

// Resolves module-scope symbol s (its type and value) if not done yet.
resolve :: fn(c: *Checker, s: u32) {
    sy := &c.syms.items[s]
    if sy.state == 2 { return }
    if sy.kind == .const_ && sy.file < 0 {
        // a universe alias of std/core
        target := sy.aux
        resolve(c, target)
        tg := c.syms.items[target]
        p := &c.syms.items[s]
        p.ty = tg.ty
        p.val = tg.val
        p.flags |= tg.flags & S_ERR
        p.state = 2
        return
    }
    if sy.state == 1 {
        cycle(c, s)
        return
    }
    sv := enter(c, sy.file, sy.unit, sy.module)
    c.syms.items[s].state = 1
    vec.push(&c.resolving, c.a, s)
    if sy.kind == .expand {
        expand_decl(c, s)
    } else if sy.kind == .lint_ {
        check_lint(c, s)
    } else {
        const_decl(c, s, false)
    }
    c.resolving.n -= 1
    c.syms.items[s].state = 2
    k := c.syms.items[s].kind
    if k != .expand && k != .lint_ { decl_tags(c, s) }
    restore(c, sv)
}

// The tags of constant declaration s, once s is complete, so that they
// may mention it (decl.tag.value); S_TAGS marks them as being evaluated.
decl_tags :: fn(c: *Checker, s: u32) {
    y := c.syms.items[s]
    tl := c.prog.files.items[y.file].parsed.tree.nodes.items[y.node].c
    if tl == 0 { return }
    set_file(c, y.file)
    if y.ty == T_TYPE && y.flags & S_ERR == 0 {
        t := cast(u32, c.vals.items[y.val].bits)
        if decl_sym(c, t) != s {
            // decl.tag.alias: ast.type_tag reads the tags of decl_of(t)
            err_at(c, 914, ast.list_at(c.t, tl, 0), "a tag on a constant that names a type declared elsewhere is never read; tag the type's own declaration")
            return
        }
    }
    c.syms.items[s].flags |= S_TAGS
    eval_tags(c, tl, s, 0, 0)
    c.syms.items[s].flags &= ~S_TAGS
}

// decl.order.cycle: s is being resolved and is needed again.  The cycle is
// the part of the resolution stack from s; E0309 is reported at its first
// declaration in (display path, position) order.
cycle :: fn(c: *Checker, s: u32) {
    start := c.resolving.n - 1
    while start > 0 && c.resolving.items[start] != s { start -= 1 }
    if expand_cycle(c, start) { return }
    if ct_cycle(c, start) { return }
    best: u32 = 0
    for i in start..c.resolving.n {
        x := c.resolving.items[i]
        c.syms.items[x].flags |= S_ERR
        if best == 0 || before(c, x, best) { best = x }
    }
    if best == 0 { best = s }
    b := c.syms.items[best]
    sv := save(c)
    set_file(c, b.file)
    c.unit = b.unit
    if b.flags & S_LOCAL != 0 { c.unit = sv.unit }
    err(c, 309, b.tok, msg_name(c, "the definition of", b.name, " depends on itself"))
    restore(c, sv)
}

// Is symbol x declared before y in (display path, position) order?
before :: fn(c: *Checker, x: u32, y: u32) -> bool {
    sx := c.syms.items[x]
    sy := c.syms.items[y]
    if sx.file != sy.file {
        return str.compare(c.prog.files.items[sx.file].src.display, c.prog.files.items[sy.file].src.display) < 0
    }
    toks := c.prog.files.items[sx.file].lexed.toks.items
    if toks[sx.tok].pos != toks[sy.tok].pos { return toks[sx.tok].pos < toks[sy.tok].pos }
    return sx.tok < sy.tok
}

// The import declaration record of const_decl d in the current file.
import_of :: fn(c: *Checker, d: u32) -> int {
    i := c.imports[c.file]
    if i < 0 { return -1 }
    while i < c.prog.imports.n && c.prog.imports.items[i].file == c.file {
        if c.prog.imports.items[i].node == d { return i }
        i += 1
    }
    return -1
}

// Checks a constant declaration (module scope, or block scope with local
// set) and sets the symbol's type and value.
const_decl :: fn(c: *Checker, s: u32, local: bool) {
    sy := c.syms.items[s]
    d := node(c, sy.node)
    v := d.b
    vn := node(c, v)
    // import (mod.import.where)
    if vn.kind == .import_expr {
        if local {
            err(c, 316, vn.tok, "an import must be a module-scope declaration")
            set_err(c, s)
            return
        }
        if d.a != 0 {
            err_at(c, 321, d.a, "an import cannot have a type annotation")
            set_err(c, s)
            return
        }
        i := import_of(c, sy.node)
        if i < 0 {
            set_err(c, s)
            return
        }
        imp := c.prog.imports.items[i]
        if imp.code != 0 {
            msg := "invalid import path (segments of a-z, 0-9 and _ separated by /)"
            if imp.code == 319 { msg = "the import path names no module (a directory with .w files)" }
            if imp.code == 320 { msg = "a module cannot import itself" }
            err(c, imp.code, vn.a, msg)
            set_err(c, s)
            return
        }
        p := &c.syms.items[s]
        p.kind = .module_
        p.aux = cast(u32, imp.module)
        return
    }
    // error declarations (err.decl.where)
    if vn.kind == .error_expr {
        if local || d.a != 0 {
            err(c, 325, vn.tok, "an error declaration must be the whole value of an untyped module-scope constant")
            set_err(c, s)
            return
        }
        if len(lex.string_value(c.lx, vn.a)) == 0 {
            err(c, 326, vn.a, "an error message must not be empty")
        }
        p := &c.syms.items[s]
        p.ty = T_ERROR
        p.val = new_val(c, Val.{ kind = .err_, ty = T_ERROR, bits = cast(u64, s) })
        return
    }
    // an invocation that expands to a function literal declares that
    // function (`f :: @prof.zoned("f", fn …)`; fn.name.display)
    if vn.kind == .macro_call || vn.kind == .insert {
        root, okx := expand(c, v, false)
        if !okx {
            set_err(c, s)
            return
        }
        if root != 0 && node(c, root).kind == .fn_expr {
            v = root
            vn = node(c, v)
        }
    }
    // a generic function or type function (generic.decl.form)
    if vn.kind == .fn_expr && vn.flags & ast.FN_TYPE == 0 && is_generic(c, v) {
        generic_decl(c, s, v, local)
        return
    }
    declared: u32 = 0
    if d.a != 0 {
        declared = type_expr(c, d.a)
        if declared == T_TYPE && vn.kind != .fn_expr {
            // `X : type : int` declares a type constant
        }
    }
    // a function literal: its signature now, its body as a job
    if vn.kind == .fn_expr && vn.flags & ast.FN_TYPE == 0 {
        fi := new_func(c, s, v, c.fc.fn_)
        ft := signature(c, v, fi)
        c.fns.items[fi].ty = ft
        p := &c.syms.items[s]
        p.aux = cast(u32, fi)
        p.ty = ft
        p.val = new_val(c, Val.{ kind = .fn_, ty = ft, bits = cast(u64, fi) })
        set_annot(c, v, ft, p.val)
        if declared != 0 && !types.is_absorbing(&c.tt, declared) && declared != ft && !types.is_absorbing(&c.tt, ft) {
            err(c, 450, vn.tok, msg_types(c, "a function of type", ft, " cannot be the value of a constant of type ", declared))
        }
        if local {
            // a local function: its body belongs to the enclosing unit (and
            // may call the function recursively, decl.order.const)
            c.syms.items[s].state = 2
            if dc_active(c) { dc_set(c, s, dc_all(c)) }
            fn_body(c, fi)
        } else {
            queue_body(c, fi)
        }
        return
    }
    // a nominal type literal: create the type first so that its members can
    // refer to it (type.struct.recursive)
    if d.a == 0 && (vn.kind == .struct_type || vn.kind == .enum_type || vn.kind == .union_type || vn.kind == .distinct_type) {
        t := nominal_decl(c, s, v, local)
        p := &c.syms.items[s]
        p.ty = T_TYPE
        p.val = type_val(c, t)
        return
    }
    c.md.ct_ctx += 1
    o := expr(c, v, declared)
    c.md.ct_ctx -= 1
    if o.mode == .err {
        set_err(c, s)
        return
    }
    if o.mode == .module {
        err(c, 311, first_tok(c, v), "a module can only be used as the left operand of '.'")
        set_err(c, s)
        return
    }
    if o.mode == .builtin {
        err(c, 465, first_tok(c, v), "a builtin function can only be called")
        set_err(c, s)
        return
    }
    if o.mode == .generic {
        err(c, 807, first_tok(c, v), "a generic function is not a value")
        set_err(c, s)
        return
    }
    if o.mode == .novalue {
        err(c, 463, first_tok(c, v), "the call has no result")
        set_err(c, s)
        return
    }
    if o.mode == .multi {
        err(c, 462, first_tok(c, v), "the call has several results")
        set_err(c, s)
        return
    }
    if o.mode == .type_ {
        if declared != 0 && declared != T_TYPE && !types.is_absorbing(&c.tt, declared) {
            err_at(c, 450, v, "a type cannot be the value of this constant")
            set_err(c, s)
            return
        }
        p := &c.syms.items[s]
        p.ty = T_TYPE
        p.val = type_val(c, o.x)
        return
    }
    ty := o.ty
    if declared != 0 {
        o = convert(c, o, v, declared)
        if o.mode == .err {
            set_err(c, s)
            return
        }
        ty = declared
    }
    if !types.is_absorbing(&c.tt, ty) && has_refs(c, ty) {
        err(c, 327, sy.tok, "a constant cannot hold pointers, slices, any or rawptr")
        set_err(c, s)
        return
    }
    // (in a definition check, a pending value too: generic.def.rtdep)
    if o.val == 0 && !types.is_absorbing(&c.tt, ty) || dc_active(c) && (o.val == V_DEFER || ty == T_UNKNOWN) {
        cv, okv := ct_value(c, o, v, "a constant's value must be known at compile time")
        if !okv {
            set_err(c, s)
            return
        }
        o.val = cv
    }
    p := &c.syms.items[s]
    p.ty = ty
    p.val = o.val
}

set_err :: fn(c: *Checker, s: u32) {
    p := &c.syms.items[s]
    p.flags |= S_ERR
    p.ty = T_ERR
    p.val = 0
}

// Does a value of type t contain a pointer, slice, any or rawptr
// (decl.const.no_refs; string is permitted)?
has_refs :: fn(c: *Checker, t: u32) -> bool {
    ty := types.get(&c.tt, t)
    switch ty.kind {
    case .ptr, .slice, .any, .rawptr: return true
    case .array, .opt: return has_refs(c, ty.elem)
    case .distinct_t:
        if ty.elem == 0 { return false }
        return has_refs(c, ty.elem)
    case .struct_t:
        for i in 0..cast(int, ty.count) {
            if has_refs(c, types.field(&c.tt, t, i).ty) { return true }
        }
        return false
    case .union_t:
        for i in 0..cast(int, ty.count) {
            vt := types.variant(&c.tt, t, i).ty
            if vt != 0 && has_refs(c, vt) { return true }
        }
        return false
    else:
        return false
    }
}

// Is fn_expr n generic: a $ parameter, a $ in a parameter or result
// type, or a `type` result (a type function)?
is_generic :: fn(c: *Checker, n: u32) -> bool {
    fe := node(c, n)
    for prm in ast.list_items(c.t, fe.a) {
        pn := node(c, prm)
        if pn.flags & ast.DOLLAR != 0 { return true }
        if has_dollar(c, pn.a) { return true }
    }
    for r in ast.list_items(c.t, fe.b) {
        if has_dollar(c, r) { return true }
    }
    return is_typefn(c, n)
}

is_typefn :: fn(c: *Checker, n: u32) -> bool {
    fe := node(c, n)
    if ast.list_len(c.t, fe.b) != 1 { return false }
    for prm in ast.list_items(c.t, fe.a) {
        if node(c, prm).flags & ast.DOLLAR == 0 { return false }    // a compile-time-only function (ct.only.fn)
    }
    r := ast.list_at(c.t, fe.b, 0)
    if node(c, r).kind == .result { r = node(c, r).a }
    rn := node(c, r)
    if rn.kind != .ident { return false }
    s := lookup_quiet(c, tok_name(c, rn.tok))
    if s == 0 { return false }
    sy := c.syms.items[s]
    return sy.kind == .type_ && sy.file < 0 && cast(u32, c.vals.items[sy.val].bits) == T_TYPE
}

// Does the subtree at n contain a `$name`?
has_dollar :: fn(c: *Checker, n: u32) -> bool {
    if n == 0 { return false }
    nd := node(c, n)
    switch nd.kind {
    case .dollar: return true
    case .ident, .int_lit, .float_lit, .char_lit, .string_lit, .true_lit, .false_lit, .none_lit:
        return false
    case .ptr_type, .opt_type, .slice_type, .paren, .unary, .deref, .select, .distinct_type:
        return has_dollar(c, nd.a)
    case .array_type, .binary, .index:
        return has_dollar(c, nd.a) || has_dollar(c, nd.b)
    case .call:
        if has_dollar(c, nd.a) { return true }
        for x in ast.list_items(c.t, nd.b) {
            if has_dollar(c, x) { return true }
        }
        return false
    case .fn_expr:
        for x in ast.list_items(c.t, nd.a) {
            if has_dollar(c, node(c, x).a) { return true }
        }
        for x in ast.list_items(c.t, nd.b) {
            if has_dollar(c, x) { return true }
        }
        return false
    case .result:
        return has_dollar(c, nd.a)
    else:
        return false
    }
}

// Checks what can be checked of a generic signature without bindings:
// parameter patterns (E0803), `$` value parameter types (E0813), variadic
// parameters (E0615) and type-function results (E0810).  Returns false
// after an error.
generic_signature :: fn(c: *Checker, n: u32) -> bool {
    fe := node(c, n)
    np := ast.list_len(c.t, fe.a)
    names: vec.Vec(u32)
    defer vec.free(&names, c.a)
    generic_names(c, n, &names)
    for i in 0..np {
        pn := node(c, ast.list_at(c.t, fe.a, i))
        if pn.flags & ast.VARIADIC != 0 && (i != np - 1 || pn.flags & ast.DOLLAR != 0) {
            err(c, 615, pn.tok + 2, "only the last parameter can be variadic, and it cannot be a $ parameter")
            return false
        }
        if !valid_pattern(c, pn.a) {
            err_at(c, 803, pn.a, "this parameter type cannot be matched against an argument type")
            return false
        }
        if pn.flags & ast.DOLLAR != 0 && !mentions(c, pn.a, vec.view(&names)) {
            t := type_expr(c, pn.a)
            if t == T_ERR { return false }
            if t != T_TYPE && !types.is_absorbing(&c.tt, t) && has_refs(c, t) {
                err_at(c, 813, pn.a, "a $ value parameter must have a type whose values can be materialised")
                return false
            }
            if t == types.T_CODE {
                err_at(c, 813, pn.a, "a $ parameter cannot have type code (a code parameter receives the argument's syntax)")
                return false
            }
        }
    }
    nr := ast.list_len(c.t, fe.b)
    for i in 0..nr {
        r := ast.list_at(c.t, fe.b, i)
        if node(c, r).kind == .result { r = node(c, r).a }
        rn := node(c, r)
        if !valid_pattern(c, r) {
            err_at(c, 803, r, "this result type cannot be matched against an expected type")
            return false
        }
        if nr > 1 && rn.kind == .ident && is_type_name(c, rn.tok) {
            t := first_tok(c, ast.list_at(c.t, fe.b, 0))
            if fe.flags & ast.RESULTS_PAREN != 0 { t -= 1 }
            err(c, 810, t, "a type function has exactly one result, 'type'")
            return false
        }
    }
    return true
}

// Is token t the name `type` (the universe type)?
is_type_name :: fn(c: *Checker, t: u32) -> bool {
    s := lookup_quiet(c, tok_name(c, t))
    if s == 0 { return false }
    sy := c.syms.items[s]
    return sy.kind == .type_ && sy.file < 0 && cast(u32, c.vals.items[sy.val].bits) == T_TYPE
}

// generic.infer.pattern: `$T`, `*P`, `?P`, `[]P`, `[N]P` (N may be `$N`),
// `F(P1, …)`; any other form must not contain `$`.
valid_pattern :: fn(c: *Checker, n: u32) -> bool {
    if !has_dollar(c, n) { return true }
    nd := node(c, n)
    switch nd.kind {
    case .dollar: return true
    case .ptr_type, .opt_type, .slice_type, .paren: return valid_pattern(c, nd.a)
    case .array_type:
        if has_dollar(c, nd.a) && node(c, nd.a).kind != .dollar { return false }
        return valid_pattern(c, nd.b)
    case .call:
        if has_dollar(c, nd.a) { return false }
        for x in ast.list_items(c.t, nd.b) {
            if !valid_pattern(c, x) { return false }
        }
        return true
    else:
        return false
    }
}

new_func :: fn(c: *Checker, s: u32, n: u32, outer: int) -> int {
    ictx: u32 = 0
    if c.cur_inst > 0 { ictx = cast(u32, c.cur_inst) }
    fl: u16 = 0
    if dc_active(c) { fl = F_DEFCODE }
    vec.push(&c.fns, c.a, Func.{ sym = s, file = c.file, node = n, module = c.module, outer = outer, unit = c.unit,
        ictx = ictx, flags = fl })
    if s != 0 && c.syms.items[s].flags & S_LOCAL == 0 && c.prog.modules.items[c.module].std { supply(c, &c.fns.items[c.fns.n - 1]) }
    return c.fns.n - 1
}

queue_body :: fn(c: *Checker, fi: int) {
    f := &c.fns.items[fi]
    if f.flags & (F_QUEUED | F_DEFCODE) != 0 { return }     // (the code of a definition check is never run)
    f.flags |= F_QUEUED
    vec.push(&c.jobs, c.a, fi)
}

set_annot :: fn(c: *Checker, n: u32, t: u32, v: u32) {
    c.a_ty[n] = t
    c.a_val[n] = v
}

// ---- name lookup ------------------------------------------------------------------

// The symbol `name` visible here without reporting anything (locals of all
// enclosing functions, then module, then universe), or 0.
lookup_quiet :: fn(c: *Checker, name: u32) -> u32 {
    i := c.locals.n - 1
    while i >= c.loc_floor {
        if c.locals.items[i].name == name { return c.locals.items[i].sym }
        i -= 1
    }
    return module_scope(c, name)
}

// The symbol named by identifier token t, or 0 after reporting E0301 /
// E0323.
lookup :: fn(c: *Checker, t: u32) -> u32 {
    name := tok_name(c, t)
    i := c.locals.n - 1
    while i >= c.loc_floor {
        l := c.locals.items[i]
        if l.name == name {
            sy := c.syms.items[l.sym]
            if i < c.fc.locals && (sy.kind == .var_ || sy.kind == .param || sy.kind == .binding) {
                err(c, 323, t, msg_name(c, "a function literal cannot refer to", name, ", a runtime local of the enclosing function"))
                return 0
            }
            return l.sym
        }
        i -= 1
    }
    if c.encl >= 0 && encl_has(c, c.encl, name) {
        err(c, 811, t, msg_name(c, "a local generic function cannot refer to", name, ", a block-scope name of its enclosing function"))
        return 0
    }
    s := module_scope(c, name)
    if s == 0 && c.file == c.prog.lint_add { s = lint_add_module(c, name, t) }
    if s == 0 {
        if miss_silent(c, name) {
            c.units.items[c.unit].err = true
            c.units.items[c.unit].soft = false
            return 0
        }
        err(c, 301, t, msg_name(c, "undefined name", name, hygiene_hint(c, name)))
        return 0
    }
    return s
}

// For E0301 of a name with quote or fresh context (macro.hyg.resolve):
// why it did not resolve, and what to do.
hygiene_hint :: fn(c: *Checker, name: u32) -> string {
    if !intern.is_alias(c.names, name) { return "" }
    m := syn.alias_module(store(c), c.names, name)
    if m < 0 { return " (made by ast.fresh: it refers only to a declaration whose name is that same identifier)" }
    b := str.builder(c.ma)
    _ = str.append(&b, " (written in a quote of module ")
    _ = str.append(&b, c.prog.modules.items[m].path)
    _ = str.append(&b, ", so it resolves in the code the quote wrote and in that module, not at the invocation; pass the name as an argument, or make it with ast.ident)")
    return str.finish(&b)
}

push_block :: fn(c: *Checker) { vec.push(&c.blocks, c.a, c.locals.n) }

// Closes the innermost block: reports an Error variable declared in it
// that was never read (stmt.error.unread_var).
pop_block :: fn(c: *Checker) {
    start := c.blocks.items[c.blocks.n - 1]
    c.blocks.n -= 1
    for i in start..c.locals.n {
        sy := c.syms.items[c.locals.items[i].sym]
        if sy.kind == .var_ && sy.ty == T_ERROR && sy.flags & S_READ == 0 && sy.flags & S_ERR == 0 {
            err(c, 502, sy.tok, msg_name(c, "the Error variable", sy.name, " is never read"))
        }
    }
    c.locals.n = start
}

// Declares local symbol s (decl.shadow.local: a name may not repeat a
// name of an enclosing block or the function scope).  Returns false after
// E0304.
declare_local :: fn(c: *Checker, s: u32) -> bool {
    sy := c.syms.items[s]
    if sy.kind == .binding && sy.flags & S_ERR == 0 && !runtime_ok(c, sy.ty, sy.tok, true) {
        c.syms.items[s].flags |= S_ERR
        return false
    }
    if sy.name == c.n_blank { return true }
    i := c.locals.n - 1
    while i >= c.fc.locals {
        if c.locals.items[i].name == sy.name {
            err(c, 304, sy.tok, msg_name(c, "", sy.name, " is already declared in this function"))
            return false
        }
        i -= 1
    }
    vec.push(&c.locals, c.a, Local.{ name = sy.name, sym = s })
    return true
}

// Is local name `name` declared in the innermost block?
in_this_block :: fn(c: *Checker, name: u32) -> u32 {
    start := c.blocks.items[c.blocks.n - 1]
    i := c.locals.n - 1
    while i >= start {
        if c.locals.items[i].name == name { return c.locals.items[i].sym }
        i -= 1
    }
    return 0
}

// ---- function bodies (jobs) --------------------------------------------------------

check_body :: fn(c: *Checker, fi: int) {
    f := c.fns.items[fi]
    if f.flags & (F_DONE | F_BUSY) != 0 { return }
    if f.flags & F_INST != 0 {
        check_inst_body(c, fi)
        return
    }
    if f.flags & F_DEFCODE != 0 { panic("check: internal error (check_body of a definition check's code)") }
    sv := enter(c, f.file, new_unit(c, f.file), f.module)
    c.fns.items[fi].unit = c.unit
    c.units.items[c.unit].node = f.node
    did := false
    if f.ictx != 0 {
        // a function nested in an instantiation: in its annotation set
        did = inst_enter(c, f.ictx)
        c.cur_inst = cast(int, f.ictx)
        c.md.ibody = true              // the instantiation's code (ct.dep.param)
        g := c.insts.items[f.ictx].gen
        if c.fns.items[g].flags & F_LOCALGEN != 0 { c.encl = g }
    }
    c.fns.items[fi].flags |= F_BUSY
    c.fns.items[fi].ebase = c.evals.n
    fn_body(c, fi)
    c.fns.items[fi].flags &= ~F_BUSY
    if did { inst_leave(c, f.ictx) }
    restore(c, sv)
}

check_test_body :: fn(c: *Checker, fi: int, d: u32) {
    sv := enter(c, fi, new_unit(c, fi), c.prog.files.items[fi].module)
    c.units.items[c.unit].node = d
    c.fc.in_test = true
    td := node(c, d)
    c.n_bodies += 1
    push_block(c)
    if td.a != 0 {
        pn := node(c, td.a)
        t := type_expr(c, pn.a)
        s := new_sym(c, Sym.{ kind = .param, state = 2, name = tok_name(c, pn.tok), file = fi, node = td.a,
            tok = pn.tok, ty = t, module = c.module, flags = S_LOCAL })
        c.ann.items[fi].sym[td.a] = s
        _ = declare_local(c, s)
    }
    _ = check_block(c, td.b)
    pop_block(c)
    restore(c, sv)
}

// ---- purity (fn.pure.transitive) --------------------------------------------------------

purity :: fn(c: *Checker) {
    n := c.fns.n
    // reverse adjacency: callers of each function
    count := vec.make(int, c.a, n + 1)
    defer vec.free_slice(c.a, count)
    for e in vec.view(&c.edges) { count[e.to + 1] += 1 }
    for i in 0..n { count[i + 1] += count[i] }
    callers := vec.make(int, c.a, c.edges.n + 1)
    defer vec.free_slice(c.a, callers)
    fill := vec.make(int, c.a, n + 1)
    defer vec.free_slice(c.a, fill)
    for e in vec.view(&c.edges) {
        callers[count[e.to] + fill[e.to]] = e.from
        fill[e.to] += 1
    }
    work: vec.Vec(int)
    defer vec.free(&work, c.a)
    for i in 0..n {
        if c.fns.items[i].flags & F_IMPURE_L != 0 {
            c.fns.items[i].flags |= F_IMPURE
            vec.push(&work, c.a, i)
        }
    }
    while work.n > 0 {
        g := vec.pop(&work)
        for k in count[g]..count[g + 1] {
            f := callers[k]
            if c.fns.items[f].flags & F_IMPURE == 0 {
                c.fns.items[f].flags |= F_IMPURE
                vec.push(&work, c.a, f)
            }
        }
    }
    for r in vec.view(&c.preqs) {
        if c.fns.items[r.fn_].flags & F_IMPURE == 0 { continue }
        set_file(c, r.file)
        c.unit = r.unit
        nm: u32 = 0
        if c.fns.items[r.fn_].sym != 0 { nm = c.syms.items[c.fns.items[r.fn_].sym].name }
        if nm != 0 {
            err(c, 602, r.tok, msg_name(c, "a contract or assert can only call pure functions;", nm, " is impure"))
        } else {
            err(c, 602, r.tok, "a contract or assert can only call pure functions")
        }
    }
}

// ---- compile-time-only types and functions (spec §13.9) -----------------------------------

// Is t a compile-time-only type (ct.only.types): `type`, or a struct,
// array, slice, pointer, optional, union or distinct type with a
// component of a compile-time-only type?  Memoised per type.
pub ct_only_type :: fn(c: *Checker, t: u32) -> bool {
    if cast(int, t) < c.ctonly.n {
        k := c.ctonly.items[cast(int, t)]
        if k == 1 { return false }
        if k == 2 { return true }
    }
    r, _ := ct_only_rec(c, t, 1)
    return r
}

// (result, the smallest depth (from 1) of a type being computed that the
// result depends on, 0 for a type not defined yet: a negative result is
// final only when that is not above d).
ct_only_rec :: fn(c: *Checker, t: u32, d: u32) -> (bool, u32) {
    NONE : u32 : 0xFFFF_FFFF
    if t == T_TYPE || t == types.T_CODE { return true, NONE }
    ty := types.get(&c.tt, t).*
    while c.ctonly.n <= cast(int, t) { vec.push(&c.ctonly, c.a, 0) }
    switch ty.kind {
    case .ptr, .slice, .array, .opt, .distinct_t, .struct_t, .union_t:
    else:
        c.ctonly.items[cast(int, t)] = 1
        return false, NONE
    }
    k := c.ctonly.items[cast(int, t)]
    if k == 1 { return false, NONE }
    if k == 2 { return true, NONE }
    if k >= 3 { return false, k - 3 }
    if ty.kind == .struct_t || ty.kind == .union_t || ty.kind == .distinct_t {
        if ty.flags & types.F_DEFINED == 0 { return false, 0 }     // not final
    }
    c.ctonly.items[cast(int, t)] = 3 + d
    r := false
    low := NONE
    n := 1
    if ty.kind == .struct_t || ty.kind == .union_t { n = cast(int, ty.count) }
    for i in 0..n {
        e := ty.elem
        if ty.kind == .struct_t { e = types.field(&c.tt, t, i).ty }
        if ty.kind == .union_t { e = types.variant(&c.tt, t, i).ty }
        if e == 0 { continue }
        x, l := ct_only_rec(c, e, d + 1)
        if x {
            r = true
            break
        }
        if l < low { low = l }
    }
    c.ctonly.items[cast(int, t)] = 0
    if r {
        c.ctonly.items[cast(int, t)] = 2
        return true, NONE
    }
    if low >= d {
        c.ctonly.items[cast(int, t)] = 1
        return false, NONE
    }
    return false, low
}

// Are compile-time-only values permitted here (ct.only.body): in a
// compile-time position, or in a type function or a function with a
// compile-time-only signature?
ct_ok :: fn(c: *Checker) -> bool { return c.md.ct_ctx > 0 || c.fc.ct }

// Does function type ft have a parameter or result of a compile-time-only
// type?
pub sig_ct_only :: fn(c: *Checker, ft: u32) -> bool {
    if ft == 0 || types.is_absorbing(&c.tt, ft) || types.kind(&c.tt, ft) != .func { return false }
    for i in 0..types.nparams(&c.tt, ft) {
        if ct_only_type(c, types.param(&c.tt, ft, i)) { return true }
    }
    for i in 0..types.nresults(&c.tt, ft) {
        if ct_only_type(c, types.result(&c.tt, ft, i)) { return true }
    }
    return false
}

// Records a use of function `to` (-1: through a function value of a type
// with a compile-time-only signature) at token tok, unless in a
// compile-time position.
ct_use :: fn(c: *Checker, to: int, tok: u32) {
    // (statically unreachable code does not count, nor does a definition
    // check's: its instantiations record their uses)
    if c.md.ct_ctx > 0 || c.md.dead > 0 || dc_active(c) { return }
    from := c.fc.fn_
    if c.fc.in_test { from = FROM_TEST }
    if from < 0 && from != FROM_TEST { return }
    vec.push(&c.ctuses, c.a, CtUse.{ from = from, to = to, unit = c.unit, file = c.file, tok = tok })
}

// Records that value v, computed at compile time, is used at run time at
// token tok (E0906 if it contains a compile-time-only function value).
mat_use :: fn(c: *Checker, v: u32, tok: u32) {
    if c.md.ct_ctx > 0 || !val_has_fn(c, v) || dc_active(c) { return }
    from := c.fc.fn_
    if c.fc.in_test { from = FROM_TEST }
    if from < 0 && from != FROM_TEST { return }
    vec.push(&c.matuses, c.a, MatUse.{ from = from, val = v, unit = c.unit, file = c.file, tok = tok })
}

// The E0485 message for a run-time use of compile-time-only function f:
// why it is (its signature, or the chain of callees that made it so).
ct_only_why :: fn(c: *Checker, f: int, why: []int) -> string {
    b := str.builder(c.ma)
    _ = str.append(&b, "'")
    _ = str.append(&b, fn_display(c, f))
    _ = str.append(&b, "' is compile-time-only and cannot be used at run time: ")
    g := f
    depth := 0
    while why[g] >= 0 && depth < 8 {
        _ = str.append(&b, "it calls '")
        _ = str.append(&b, fn_display(c, why[g]))
        _ = str.append(&b, "', which is compile-time-only; ")
        g = why[g]
        depth += 1
    }
    ft := c.fns.items[g].ty
    found := false
    if ft != 0 && !types.is_absorbing(&c.tt, ft) && types.kind(&c.tt, ft) == .func {
        fl := &c.prog.files.items[c.fns.items[g].file]
        fe := fl.parsed.tree.nodes.items[c.fns.items[g].node]
        for i in 0..types.nparams(&c.tt, ft) {
            pt := types.param(&c.tt, ft, i)
            if !ct_only_type(c, pt) || i >= ast.list_len(&fl.parsed.tree, fe.a) { continue }
            pn := fl.parsed.tree.nodes.items[ast.list_at(&fl.parsed.tree, fe.a, i)]
            nm := intern.name(c.names, fl.lexed.toks.items[pn.tok].aux)
            _ = str.append(&b, "its parameter '")
            _ = str.append(&b, nm)
            _ = str.append(&b, "' has type '")
            types.write_name(&c.tt, pt, &b)
            _ = str.append(&b, "'")
            found = true
            break
        }
        if !found {
            for i in 0..types.nresults(&c.tt, ft) {
                rt := types.result(&c.tt, ft, i)
                if !ct_only_type(c, rt) { continue }
                _ = str.append(&b, "its result has type '")
                types.write_name(&c.tt, rt, &b)
                _ = str.append(&b, "'")
                found = true
                break
            }
        }
    }
    if !found { _ = str.append(&b, "it uses compile-time-only values") }
    _ = str.append(&b, " (call it in '#run' or another compile-time position, or make the parameter a '$' parameter)")
    return str.finish(&b)
}

// ct.only.fn: the least fixpoint over the uses, from the functions with
// compile-time-only signatures; then E0485 for every use by run-time code
// (main and the tests) and E0906 for compile-time-only function values
// that cross into the program (ct.only.runtime).
ct_only_fixpoint :: fn(c: *Checker) {
    n := c.fns.n
    count := vec.make(int, c.a, n + 1)
    defer vec.free_slice(c.a, count)
    for e in vec.view(&c.ctuses) {
        if e.from >= 0 && e.to >= 0 { count[e.to + 1] += 1 }
    }
    for i in 0..n { count[i + 1] += count[i] }
    users := vec.make(int, c.a, c.ctuses.n + 1)
    defer vec.free_slice(c.a, users)
    fill := vec.make(int, c.a, n + 1)
    defer vec.free_slice(c.a, fill)
    for e in vec.view(&c.ctuses) {
        if e.from < 0 || e.to < 0 { continue }
        users[count[e.to] + fill[e.to]] = e.from
        fill[e.to] += 1
    }
    work: vec.Vec(int)
    defer vec.free(&work, c.a)
    for i in 0..n {
        if c.fns.items[i].flags & F_CTSIG != 0 { vec.push(&work, c.a, i) }
    }
    for e in vec.view(&c.ctuses) {
        if e.to < 0 && e.from >= 0 { vec.push(&work, c.a, e.from) }
    }
    // why each function is compile-time-only (for E0485): -1 its signature
    // or a call through a compile-time-only function type, else the callee
    why := vec.make(int, c.a, n + 1)
    defer vec.free_slice(c.a, why)
    for f in vec.view(&work) {
        c.fns.items[f].flags |= F_CTONLY
        why[f] = -1
    }
    while work.n > 0 {
        g := vec.pop(&work)
        for k in count[g]..count[g + 1] {
            f := users[k]
            if c.fns.items[f].flags & F_CTONLY == 0 {
                c.fns.items[f].flags |= F_CTONLY
                why[f] = g
                vec.push(&work, c.a, f)
            }
        }
    }
    sv := save(c)
    for e in vec.view(&c.ctuses) {
        if e.from != FROM_TEST && (e.from != c.main_fn || e.from < 0) { continue }
        if e.to >= 0 && c.fns.items[e.to].flags & F_CTONLY == 0 { continue }
        set_file(c, e.file)
        c.unit = e.unit
        if e.to >= 0 {
            err(c, 485, e.tok, ct_only_why(c, e.to, why))
        } else {
            err(c, 485, e.tok, "a compile-time-only function cannot be used at run time")
        }
    }
    for m in vec.view(&c.matuses) {
        if m.from >= 0 && c.fns.items[m.from].flags & F_CTONLY != 0 { continue }
        if !val_has_ct_fn(c, m.val) { continue }
        set_file(c, m.file)
        c.unit = m.unit
        err(c, 906, m.tok, "a compile-time-only function cannot be used at run time")
    }
    restore(c, sv)
}

// Does value v contain a value of a compile-time-only function?
val_has_ct_fn :: fn(c: *Checker, v: u32) -> bool {
    if v <= V_DEFER { return false }
    x := c.vals.items[v]
    switch x.kind {
    case .fn_: return c.fns.items[cast(int, x.bits)].flags & F_CTONLY != 0
    case .opt_some, .union_: return val_has_ct_fn(c, x.a)
    case .agg:
        for i in 0..cast(int, x.b) {
            if val_has_ct_fn(c, c.velems.items[cast(int, x.a) + i]) { return true }
        }
        return false
    else: return false
    }
}

// Does value v contain a function value (that could be compile-time-only)?
val_has_fn :: fn(c: *Checker, v: u32) -> bool {
    if v <= V_DEFER { return false }
    x := c.vals.items[v]
    switch x.kind {
    case .fn_: return true
    case .opt_some, .union_: return val_has_fn(c, x.a)
    case .agg:
        for i in 0..cast(int, x.b) {
            if val_has_fn(c, c.velems.items[cast(int, x.a) + i]) { return true }
        }
        return false
    else: return false
    }
}

// ---- the entry point (entry.main.sig) ----------------------------------------------------

check_main :: fn(c: *Checker) {
    s := scope_find(c, 0, c.n_main)
    if s == 0 {
        if !c.opt.lib && c.prog.modules.items[0].count > 0 {
            c.unit = 0
            c.units.items[0].err = false
            diag.add(c.ds, c.a, 0, 0, 2, "the program has no 'main :: fn(sys: *System) -> int'")
        }
        return
    }
    sy := c.syms.items[s]
    if sy.flags & S_ERR != 0 { return }
    c.main_sym = s
    if sy.kind == .const_ && known(sy.val) && c.vals.items[sy.val].kind == .fn_ { c.main_fn = cast(int, c.vals.items[sy.val].bits) }
    set_file(c, sy.file)
    c.unit = new_unit(c, sy.file)
    ok_sig := false
    if sy.kind == .const_ && types.kind(&c.tt, sy.ty) == .func {
        ft := sy.ty
        st := system_type(c)
        ok_sig = types.nparams(&c.tt, ft) == 1 && types.nresults(&c.tt, ft) == 1 &&
            types.result(&c.tt, ft, 0) == T_INT && !types.is_unsafe_fn(&c.tt, ft) && !types.is_variadic(&c.tt, ft) &&
            (st == 0 || types.param(&c.tt, ft, 0) == types.ptr(&c.tt, st))
    }
    if sy.flags & S_GENERIC != 0 { ok_sig = false }
    if !ok_sig && sy.ty != T_ERR {
        err(c, 3, sy.tok, "main must have type fn(sys: *System) -> int")
    }
}
