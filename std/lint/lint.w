// std/lint: lints, W functions that read the checked program and report
// diagnostics (spec §18.11, §24.8).
//
// `#lint e` at module scope enables the lint `e` for its module. After the
// whole program has checked without errors, the compiler calls the lint's
// `run` once per module with a read-only `View` of the checked module, an
// allocator and a `diag.Sink`. Each report is a warning (an error with
// `deny` or `--lint=deny`) named by its error constant, such as
// `std/lint.DiscardedError`.
//
// The view's queries answer for code of program text: the module's items,
// their expansions, checked types, names, callees, tags, doc comments
// (`ast.doc`) and purity. Every function is pure and compile-time-only
// (spec ct.only.fn). The compiler implements the functions listed in spec
// std.src.supplied and the internal hooks below (their bodies here are
// placeholders); the internal part of the module is the compiler's (spec
// std.src.internal).
//
// Standard lints: `discarded_errors`, `documented`, `switch_else` and
// `switch_else_of(T)`; `intended_else` is the tag that exempts an `else`
// from the last two.
//
// Errors: `DiscardedError`, `Undocumented` and `SwitchElse`, reported by
// the standard lints.
ast  :: import "std/ast"
diag :: import "std/diag"
mem  :: import "std/mem"
raw  :: import "std/raw"

// A lint: `run` is called once per module that enables it (spec lint.when).
pub Lint :: struct {
    pub run:  fn(v: *View, a: *Allocator, d: *diag.Sink)
    // Reports are errors (spec lint.severity).
    pub deny: bool
}

// Returns l with `deny` set: its reports are errors.
//
// Pure.
pub deny :: fn(l: Lint) -> Lint {
    r := l
    r.deny = true
    return r
}

// The read-only view of the checked module that a lint run gets.
pub View :: struct {
    path:   string
    items:  []code
}

// ---- the module -----------------------------------------------------------------------------------

// Returns the canonical path of the linted module (spec mod.path.canonical).
//
// Pure.
pub module :: fn(v: *View) -> string { return v.path }

// Returns the module's items as written in its files: constant
// declarations, tests, module-scope invocations and `#insert`s, in
// (display path, position) order. The declarations an invocation splices
// are its `expansion`. The slice is a view, valid during the run.
//
// Pure.
pub decls :: fn(v: *View) -> []code { return v.items }

// Returns the spliced result of invocation or `#insert` inv: an
// expression, a statement, a declaration or a list; absent if inv is not
// one, if it expanded to nothing, or in a generic body.
//
// Pure.
#tag raw.supplied
pub expansion :: fn(v: *View, inv: code) -> code { return ast.absent() }

// ---- types and names ----------------------------------------------------------------------------------

// Returns the checked type of expression e, and false if e has none (a
// statement, a node of a generic body, synthetic code).
//
// Pure.
#tag raw.supplied
pub expr_type :: fn(v: *View, e: code) -> (type, bool) { return int, false }

// Returns the compile-time value that the checker gave expression e (a
// constant, a case value, an enum member), as a `value` node of its type
// and canonical text (`ast.Value`, spec type.name.ct_value); absent if e
// has none or its value cannot be materialised.
//
// Pure.
#tag raw.supplied
pub value :: fn(v: *View, e: code) -> code { return ast.absent() }

// Returns the type that type expression t denotes, and false if t is not
// one of the checked program.
//
// Pure.
#tag raw.supplied
pub denoted :: fn(v: *View, t: code) -> (type, bool) { return int, false }

// What a name denotes (`target`): the declaring node of a local
// (`var_decl`, a binding's statement, a local constant), parameter or
// module-scope constant, the name of a builtin or universe name, or the
// path of a module.
pub Target :: union { absent; local: code; param: code; decl: code; builtin: string; module: string }

// Returns what identifier or selection e denotes (for a call: its
// callee), or `.absent` if e is not a name of the checked program.
//
// Pure.
pub target :: fn(v: *View, e: code) -> Target {
    k, c, s := target_of(e)
    switch k {
    case 1: return .local(c)
    case 2: return .param(c)
    case 3: return .decl(c)
    case 4: return .builtin(s)
    case 5: return .module(s)
    else: return .absent
    }
}

#tag raw.supplied
target_of :: fn(e: code) -> (int, code, string) { return 0, ast.absent(), "" }

// Returns the constant declaration of the function that call `call`
// calls directly (for a generic function, its declaration), in any module;
// absent for a call through a function value, of a builtin or of a
// function literal.
//
// Pure.
#tag raw.supplied
pub callee :: fn(v: *View, call: code) -> code { return ast.absent() }

// Reports whether `call` is a call of a builtin function (spec Appendix A).
//
// Pure.
#tag raw.supplied
pub is_builtin_call :: fn(v: *View, call: code) -> bool { return false }

// Returns the canonical path of the module whose text d is, or "" for
// synthetic code.
//
// Pure.
#tag raw.supplied
pub module_of :: fn(v: *View, d: code) -> string { return "" }

// Returns the value of the first tag of declaration or case clause d
// whose value has type T (spec decl.tag.inert), or none.
//
// Pure.
#tag raw.supplied
pub tag :: fn(v: *View, d: code, $T: type) -> ?T { return none }

// Reports whether declaration or case clause d has a tag of type T.
//
// Pure.
pub has_tag :: fn(v: *View, d: code, $T: type) -> bool { return tag(v, d, T) != none }

// Reports whether d declares a function that is pure (spec
// fn.pure.transitive); false for generic functions and other declarations.
//
// Pure.
#tag raw.supplied
pub is_pure :: fn(v: *View, d: code) -> bool { return false }

// Returns the location of c (spec macro.loc.rule, with the display path);
// code without a position is located at the `#lint` operand.
//
// Pure.
pub loc :: fn(v: *View, c: code) -> diag.Loc {
    f, l, k := position(c)
    return diag.Loc.{ file = f, line = l, col = k }
}

#tag raw.supplied
position :: fn(c: code) -> (string, int, int) { return "", 0, 0 }

// ---- the driver (the compiler calls run_lint) --------------------------------------------------------

// Runs lint l over module m: one compile-time evaluation (spec lint.when).
run_lint :: fn(l: Lint, m: int) -> code {
    a := heap()
    n := items(m)
    xs: []code
    xs, err := mem.make(a, n)
    if err != ok { return ast.absent() }
    for i in 0..n { xs[i] = item(m, i) }
    v := View.{ path = path(m), items = xs }
    d := diag.Sink.{ data = to_any(a), report = report }
    l.run(&v, a, &d)
    return ast.absent()
}

report :: fn(data: any, err: Error, loc: diag.Loc, msg: string)
    requires err != ok
{
    emit(error_name(err), loc.file, loc.line, loc.col, msg)
}

#tag raw.supplied
items :: fn(m: int) -> int { return 0 }
#tag raw.supplied
item :: fn(m: int, i: int) -> code { return ast.absent() }
#tag raw.supplied
path :: fn(m: int) -> string { return "" }
#tag raw.supplied
emit :: fn(name: string, file: string, line: int, col: int, msg: string) {}
#tag raw.supplied
heap :: fn() -> *Allocator { panic("std/lint: heap is implemented by the compiler") }

// ---- standard lints -------------------------------------------------------------------------------------

// The report of `discarded_errors`.
pub DiscardedError :: error "an error result is discarded in a test"

// A lint that reports every `_` discarding an `Error` result in the
// module's tests (`_ = f()`, `x, _ := g()`), including the tests that
// invocations generate: a test should check the errors it gets.
pub discarded_errors :: Lint.{ run = run_discarded }

run_discarded :: fn(v: *View, a: *Allocator, d: *diag.Sink) {
    for x in decls(v) { discards_in_item(v, d, x) }
}

discards_in_item :: fn(v: *View, d: *diag.Sink, x: code) {
    n := ast.node(x)
    if t := n.test_decl {
        discards(v, d, t.body)
    } else if n.macro_call != none || n.insert != none {
        e := expansion(v, x)
        if ast.category(e) == .list {
            for i in 0..ast.count(e) { discards_in_item(v, d, ast.at(e, i)) }
        } else if ast.present(e) {
            discards_in_item(v, d, e)
        }
    }
}

// The discards in c and its children, and in the expansions of the
// invocations among them.
discards :: fn(v: *View, d: *diag.Sink, c: code) {
    n := ast.node(c)
    if x := n.or_else {
        // the else clause handles the error: its left side gets the other results
        discards(v, d, x.body)
        return
    }
    if x := n.assign { discards_in(v, d, x) }
    if x := n.define { discards_in(v, d, x) }
    if n.macro_call != none || n.insert != none {
        discards(v, d, expansion(v, c))
        return
    }
    kids := ast.children(c)
    for i in 0..ast.count(kids) { discards(v, d, ast.at(kids, i)) }
}

discards_in :: fn(v: *View, d: *diag.Sink, x: ast.Assign) {
    nl := ast.count(x.left)
    nr := ast.count(x.right)
    if nr == 1 && nl > 1 {
        // `a, _ := f()`: the results of f
        if call := ast.node(ast.at(x.right, 0)).call {
            ft, known := expr_type(v, call.callee)
            if !known { return }
            if fi := type_info(ft).function {
                for i in 0..min(nl, fi.results) {
                    if is_blank(ast.at(x.left, i)) && is_error(result_info(ft, i)) { discarded(v, d, ast.at(x.left, i)) }
                }
            }
        }
        return
    }
    for i in 0..min(nl, nr) {
        if !is_blank(ast.at(x.left, i)) { continue }
        t, known := expr_type(v, ast.at(x.right, i))
        if known && is_error(t) { discarded(v, d, ast.at(x.left, i)) }
    }
}

discarded :: fn(v: *View, d: *diag.Sink, at: code) {
    diag.report(d, DiscardedError, loc(v, at), "an error result is discarded with '_' in a test: check it (assert(err == ok))")
}

is_blank :: fn(c: code) -> bool {
    if s := ast.node(c).ident { return s == "_" }
    return false
}

is_error :: fn(t: type) -> bool {
    switch type_info(t) {
    case .error_value: return true
    else: return false
    }
}

// The report of `documented`.
pub Undocumented :: error "a pub declaration has no doc comment"

// A lint that reports every `pub` constant declaration of the module that
// has no doc comment (spec lex.comment.doc), as std/STYLE.md requires.
// Declarations spliced by invocations are not reported (their doc is the
// macro's).
pub documented :: Lint.{ run = run_documented }

run_documented :: fn(v: *View, a: *Allocator, d: *diag.Sink) {
    for x in decls(v) {
        if c := ast.node(x).const_decl {
            if c.is_pub && ast.doc(x) == none {
                diag.report(d, Undocumented, loc(v, c.name), ast.join(ast.name(c.name), " has no doc comment"))
            }
        }
    }
}

// The report of `switch_else` and `switch_else_of`.
pub SwitchElse :: error "a switch on an enum or union has an else clause"

// The type of `intended_else`.
pub IntendedElse :: struct {}

// The tag of an `else` that is meant to take the members a switch does
// not list, including those added later: `#tag lint.intended_else` on the
// line before `else:` exempts it from `switch_else` and `switch_else_of`.
pub intended_else :: IntendedElse.{}

// A lint that reports the `else` of every switch on an enum or union (or a
// pointer to a union) in the module, naming the members or variants it
// covers. Such an `else` turns off the exhaustiveness check: a member
// added later goes to it silently. Enable it for a whole program for one
// run with `w check --lint-add=lint.switch_else`; tag an intended `else`
// with `intended_else`. Switches in the bodies of generic functions, whose
// operand types are not known, are not reported.
pub switch_else :: Lint.{ run = run_switch_else }

// Returns a lint that reports what `switch_else` does, for the switches on
// T (or on a pointer to T, a union) only: after adding a member to T, the
// `else`s that now take it.
//
// Pure.
pub switch_else_of :: fn($T: type) -> Lint
    requires is_switch_type(T)
{
    return Lint.{ run = fn(v: *View, a: *Allocator, d: *diag.Sink) { switch_elses(v, d, T, true) } }
}

// Is t an enum or union type (switch_else_of)?
is_switch_type :: fn(t: type) -> bool {
    switch type_info(base_of(t)) {
    case .enumeration, .tagged: return true
    else: return false
    }
}

// t without its `distinct` layers.
base_of :: fn(t: type) -> type {
    b := t
    while true {
        if x := type_info(b).distinct_type { b = x } else { return b }
    }
    return b
}

run_switch_else :: fn(v: *View, a: *Allocator, d: *diag.Sink) { switch_elses(v, d, int, false) }

// Reports the else clauses of the module's switches (only: those on want).
switch_elses :: fn(v: *View, d: *diag.Sink, want: type, only: bool) {
    for x in decls(v) { elses_in(v, d, x, want, only) }
}

// The switches in c and its children, and in the expansions of the
// invocations among them.
elses_in :: fn(v: *View, d: *diag.Sink, c: code, want: type, only: bool) {
    n := ast.node(c)
    if n.macro_call != none || n.insert != none {
        elses_in(v, d, expansion(v, c), want, only)
        return
    }
    if s := n.switch_stmt { switch_else_at(v, d, s, want, only) }
    kids := ast.children(c)
    for i in 0..ast.count(kids) { elses_in(v, d, ast.at(kids, i), want, only) }
}

switch_else_at :: fn(v: *View, d: *diag.Sink, s: ast.Switch, want: type, only: bool) {
    els := ast.absent()
    for i in 0..ast.count(s.cases) {
        if k := ast.node(ast.at(s.cases, i)).case_clause {
            if k.is_else { els = ast.at(s.cases, i) }
        }
    }
    if !ast.present(els) || has_tag(v, els, IntendedElse) { return }
    t, known := expr_type(v, s.operand)
    if !known { return }
    if p := type_info(t).pointer {
        if type_info(base_of(p)).tagged != none { t = p }
    }
    if only && t != want { return }
    b := base_of(t)
    is_enum := type_info(b).enumeration != none
    if !is_enum && type_info(b).tagged == none { return }
    count := 0
    if e := type_info(b).enumeration { count = e.members }
    if u := type_info(b).tagged { count = u }
    msg := ast.join("the else of this switch on ", type_name(t), " covers")
    covered := 0
    for x in 0..count {
        if listed(v, s.cases, member_name(b, x, is_enum), is_enum) { continue }
        if covered > 0 { msg = ast.join(msg, ",") }
        msg = ast.join(msg, " .", member_name(b, x, is_enum))
        covered += 1
    }
    if covered == 0 {
        msg = ast.join(msg, " nothing: every member is listed (remove the else)")
    } else {
        msg = ast.join(msg, " (list them, or tag the else: #tag lint.intended_else)")
    }
    diag.report(d, SwitchElse, loc(v, els), msg)
}

// Does a case of cases list the member or variant named m?
listed :: fn(v: *View, cases: code, m: string, is_enum: bool) -> bool {
    for i in 0..ast.count(cases) {
        if k := ast.node(ast.at(cases, i)).case_clause {
            for j in 0..ast.count(k.values) {
                if case_member(v, ast.at(k.values, j), is_enum) == m { return true }
            }
        }
    }
    return false
}

// The name of member or variant i of enum or union b.
member_name :: fn(b: type, i: int, is_enum: bool) -> string {
    if is_enum { return member_info(b, i).name }
    return variant_info(b, i).name
}

// The member or variant that case value c names ("": not known): for an
// enum its value's member, for a union the variant of `.v`, `.v(x)` or
// `U.v`.
case_member :: fn(v: *View, c: code, is_enum: bool) -> string {
    if is_enum {
        if x := ast.node(value(v, c)).value { return last_name(x.text) }
        return ""
    }
    n := ast.node(c)
    if call := n.call { n = ast.node(call.callee) }
    if x := n.implicit_sel { return ast.name(x) }
    if x := n.select { return ast.name(x.name) }
    return ""
}

// The text after the last '.' of the canonical text of an enum value
// (`main.Color.red`: red).
last_name :: fn(t: string) -> string {
    i := len(t)
    while i > 0 && t[i - 1] != '.' { i -= 1 }
    return t[i..]
}
