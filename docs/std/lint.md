# std/lint

Lints, W functions that read the checked program and report
diagnostics (spec §18.11, §24.8).

`#lint e` at module scope enables the lint `e` for its module. After the
whole program has checked without errors, the compiler calls the lint's
`run` once per module with a read-only `View` of the checked module, an
allocator and a `diag.Sink`. Each report is a warning (an error with
`deny` or `--lint=deny`) named by its error constant, such as
`std/lint.DiscardedError`.

The view's queries answer for code of program text: the module's items,
their expansions, checked types, names, callees, tags, doc comments
(`ast.doc`) and purity. Every function is pure and compile-time-only
(spec ct.only.fn). The compiler implements the functions listed in spec
std.src.supplied and the internal hooks below (their bodies here are
placeholders); the internal part of the module is the compiler's (spec
std.src.internal).

Standard lints: `discarded_errors`, `documented`, `switch_else` and
`switch_else_of(T)`; `intended_else` is the tag that exempts an `else`
from the last two.

Errors: `DiscardedError`, `Undocumented` and `SwitchElse`, reported by
the standard lints.

Declarations: [`Lint`](#lint) · [`deny`](#deny) · [`View`](#view) · [`module`](#module) · [`decls`](#decls) · [`expansion`](#expansion) · [`expr_type`](#expr_type) · [`value`](#value) · [`denoted`](#denoted) · [`Target`](#target) · [`target`](#target-1) · [`callee`](#callee) · [`is_builtin_call`](#is_builtin_call) · [`module_of`](#module_of) · [`tag`](#tag) · [`has_tag`](#has_tag) · [`is_pure`](#is_pure) · [`loc`](#loc) · [`DiscardedError`](#discardederror) · [`discarded_errors`](#discarded_errors) · [`Undocumented`](#undocumented) · [`documented`](#documented) · [`SwitchElse`](#switchelse) · [`IntendedElse`](#intendedelse) · [`intended_else`](#intended_else) · [`switch_else`](#switch_else) · [`switch_else_of`](#switch_else_of)

## `Lint`

```w
pub Lint :: struct {
    pub run:  fn(v: *View, a: *Allocator, d: *diag.Sink)
    // Reports are errors (spec lint.severity).
    pub deny: bool
}
```

A lint: `run` is called once per module that enables it (spec lint.when).

## `deny`

```w
pub deny :: fn(l: Lint) -> Lint
```

Returns l with `deny` set: its reports are errors.

Pure.

Example:

```w
// A declaration of a module named with a single letter.
ShortName :: error "a one-letter declaration name"

// Reports declarations whose name has one letter.
short_names :: lint.Lint.{ run = run_short_names }

run_short_names :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    for x in lint.decls(v) {
        if c := ast.node(x).const_decl {
            if len(ast.name(c.name)) == 1 { diag.report(d, ShortName, lint.loc(v, c.name), ast.name(c.name)) }
        }
    }
}

// This module enables its own lint and passes it.
#lint short_names
#lint lint.discarded_errors

// lint.deny makes a lint's reports errors; it runs at compile time.
denied :: fn() -> bool { return !short_names.deny && lint.deny(short_names).deny }

assert(#run denied())
```

## `View`

```w
pub View :: struct { … }
```

The read-only view of the checked module that a lint run gets.

## `module`

```w
pub module :: fn(v: *View) -> string
```

Returns the canonical path of the linted module (spec mod.path.canonical).

Pure.

## `decls`

```w
pub decls :: fn(v: *View) -> []code
```

Returns the module's items as written in its files: constant
declarations, tests, module-scope invocations and `#insert`s, in
(display path, position) order. The declarations an invocation splices
are its `expansion`. The slice is a view, valid during the run.

Pure.

## `expansion`

```w
pub expansion :: fn(v: *View, inv: code) -> code
```

Returns the spliced result of invocation or `#insert` inv: an
expression, a statement, a declaration or a list; absent if inv is not
one, if it expanded to nothing, or in a generic body.

Pure.

## `expr_type`

```w
pub expr_type :: fn(v: *View, e: code) -> (type, bool)
```

Returns the checked type of expression e, and false if e has none (a
statement, a node of a generic body, synthetic code).

Pure.

## `value`

```w
pub value :: fn(v: *View, e: code) -> code
```

Returns the compile-time value that the checker gave expression e (a
constant, a case value, an enum member), as a `value` node of its type
and canonical text (`ast.Value`, spec type.name.ct_value); absent if e
has none or its value cannot be materialised.

Pure.

## `denoted`

```w
pub denoted :: fn(v: *View, t: code) -> (type, bool)
```

Returns the type that type expression t denotes, and false if t is not
one of the checked program.

Pure.

## `Target`

```w
pub Target :: union { absent; local: code; param: code; decl: code; builtin: string; module: string }
```

What a name denotes (`target`): the declaring node of a local
(`var_decl`, a binding's statement, a local constant), parameter or
module-scope constant, the name of a builtin or universe name, or the
path of a module.

## `target`

```w
pub target :: fn(v: *View, e: code) -> Target
```

Returns what identifier or selection e denotes (for a call: its
callee), or `.absent` if e is not a name of the checked program.

Pure.

## `callee`

```w
pub callee :: fn(v: *View, call: code) -> code
```

Returns the constant declaration of the function that call `call`
calls directly (for a generic function, its declaration), in any module;
absent for a call through a function value, of a builtin or of a
function literal.

Pure.

## `is_builtin_call`

```w
pub is_builtin_call :: fn(v: *View, call: code) -> bool
```

Reports whether `call` is a call of a builtin function (spec Appendix A).

Pure.

## `module_of`

```w
pub module_of :: fn(v: *View, d: code) -> string
```

Returns the canonical path of the module whose text d is, or "" for
synthetic code.

Pure.

## `tag`

```w
pub tag :: fn(v: *View, d: code, $T: type) -> ?T
```

Returns the value of the first tag of declaration or case clause d
whose value has type T (spec decl.tag.inert), or none.

Pure.

## `has_tag`

```w
pub has_tag :: fn(v: *View, d: code, $T: type) -> bool
```

Reports whether declaration or case clause d has a tag of type T.

Pure.

## `is_pure`

```w
pub is_pure :: fn(v: *View, d: code) -> bool
```

Reports whether d declares a function that is pure (spec
fn.pure.transitive); false for generic functions and other declarations.

Pure.

## `loc`

```w
pub loc :: fn(v: *View, c: code) -> diag.Loc
```

Returns the location of c (spec macro.loc.rule, with the display path);
code without a position is located at the `#lint` operand.

Pure.

## `DiscardedError`

```w
pub DiscardedError :: error "an error result is discarded in a test"
```

The report of `discarded_errors`.

## `discarded_errors`

```w
pub discarded_errors :: Lint.{ run = run_discarded }
```

A lint that reports every `_` discarding an `Error` result in the
module's tests (`_ = f()`, `x, _ := g()`), including the tests that
invocations generate: a test should check the errors it gets.

## `Undocumented`

```w
pub Undocumented :: error "a pub declaration has no doc comment"
```

The report of `documented`.

## `documented`

```w
pub documented :: Lint.{ run = run_documented }
```

A lint that reports every `pub` constant declaration of the module that
has no doc comment (spec lex.comment.doc), as std/STYLE.md requires.
Declarations spliced by invocations are not reported (their doc is the
macro's).

## `SwitchElse`

```w
pub SwitchElse :: error "a switch on an enum or union has an else clause"
```

The report of `switch_else` and `switch_else_of`.

## `IntendedElse`

```w
pub IntendedElse :: struct {}
```

The type of `intended_else`.

## `intended_else`

```w
pub intended_else :: IntendedElse.{}
```

The tag of an `else` that is meant to take the members a switch does
not list, including those added later: `#tag lint.intended_else` on the
line before `else:` exempts it from `switch_else` and `switch_else_of`.

Example:

```w
Level :: enum { debug; info; warn; fail }

loud :: fn(l: Level) -> bool {
    switch l {
    case .warn, .fail: return true
    #tag lint.intended_else
    else: return false
    }
}

assert(loud(.fail) && !loud(.info))
```

## `switch_else`

```w
pub switch_else :: Lint.{ run = run_switch_else }
```

A lint that reports the `else` of every switch on an enum or union (or a
pointer to a union) in the module, naming the members or variants it
covers. Such an `else` turns off the exhaustiveness check: a member
added later goes to it silently. Enable it for a whole program for one
run with `w check --lint-add=lint.switch_else`; tag an intended `else`
with `intended_else`. Switches in the bodies of generic functions, whose
operand types are not known, are not reported.

## `switch_else_of`

```w
pub switch_else_of :: fn($T: type) -> Lint
    requires is_switch_type(T)
```

Returns a lint that reports what `switch_else` does, for the switches on
T (or on a pointer to T, a union) only: after adding a member to T, the
`else`s that now take it.

Pure.

