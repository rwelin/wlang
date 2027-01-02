> **Plan (final, 2027-01-01).** Compile-time functions without colour: model
> **AS** ("A with shared bodies"), which the user chose as "the best long term
> design".
>
> - **Milestones:** M0, M1, M2a, M2b, M3 and M4, entered in `docs/roadmap.md`
>   as "ctfn M0–M4" (the roadmap's M5 and M6 are the macro milestones).
> - **Evidence:** seven design rounds, with two independent reviews each, and
>   the counterexample programs of every round. The full design, with its
>   rationale and the rejected alternatives (A\*, SE-min, per-site D14), is in
>   the ctfn design archive (outside the repository), `design-final.md`.
> - **Retire:** each milestone moves its part of §3 into `docs/spec.md`, and
>   its lowering into `docs/ir.md`. M3 moves the model into the tutorial and
>   `compiler/README.md`. M4 deletes this file.
> - **User decisions (2027-01-01):** all six accepted as recommended: D14
>   errors against traps; regressions R1–R5; `$T` traps behind run-time
>   conditions; the M2a stop point is kept; M4 drops `$` on `type` parameters;
>   the milestone order M0–M4, after CL23.

# Compile-time functions without colour

Today a non-`$` parameter of type `type` makes its whole function
compile-time-only: the function is "coloured" by its parameter list.
`field_names :: fn(t: type) -> [field_count(t)]string` cannot be written, and
the `$t` spelling of the same function fails inside its loop.

This plan removes the colour:

- A `type` parameter is a compile-time parameter, with or without `$`.
- A call with a constant type is **specialised**. The specialisation may run
  at run time.
- A call with a type held in a variable is **late**. It runs a **shared body**,
  in which the type is an ordinary value.
- Whether a function is compile-time-only is inferred per body, from what its
  reachable code does.

## 1. Summary

**The user's program works as written** (with its `0..N` typo fixed to
`0..field_count(t)`):

```
FIELD_NAMES :: #run field_names(System)
field_count :: fn(t: type) -> int { return unwrap(type_info(t).record) }
field_names :: fn(t: type) -> [field_count(t)]string {
    ret : [field_count(t)]string
    for i in 0..field_count(t) { f := field_info(t, i); ret[i] = f.name }
    return ret
}
```

- `field_names(System)` is specialised. Its result type is computed through
  `field_count(System)`, which is 9.
- The body is compile-time-only, because `f` is a `FieldInfo` and `i` is a
  run-time index. That is fine inside `#run`.
- `main` loops over the materialised `[9]string`.

**The rule for users:**

> A constant type is specialised: it can be used as a type, and the function
> may run at run time. A type in a variable is a value: it can be passed only
> to parameters that use it as a value, and the compiler names the use that
> prevents it.
>
> A trap or failed `requires` for a particular type is a compile error where
> ordinary code reaches it. Inside generic code, behind a run-time condition,
> it is a run-time trap.

**Cost:** about **+1 950 net lines** of compiler code, ±25%, over six
milestones. M1 and M2 improve today's `$T` generics on their own, before the
model changes in M3.

## 2. Decisions

The user chose AS. The recommendations below stand unless the user decides
otherwise. The items marked ★ are the ones the user was asked about.

| # | Decision | As planned |
|---|---|---|
| D1 | Model | AS |
| D2 | Compile-time parameters | `$` parameters, inferred names, and parameters whose type is the universe identifier `type` |
| ★ D3 | `$` on `type` parameters | Optional after M3; dropped from std, the tutorial, the compiler and the spec in M4 |
| D4 | Computed `$n: int` arguments | No |
| ★ D5/D6 | A definition check of every generic | Yes, subject to the M2a stop point (§6) |
| D7 | Static reachability in instantiations | Yes (M1) |
| D8 | Constant bindings of a static `if v :=` or `switch` | Only where the operand depends on a compile-time parameter |
| D9 | Value uses and aliases | A value use is the shared body if every compile-time parameter is shareable, else E0807. `isi :: is_int` is an alias; `isi : F : is_int` is a value |
| D10 | Compile-time arguments that refer to no run-time local | Evaluated at compile time. E0901–E0903 make the call late if the parameter is shareable, else E0486. In an instantiation, a dependent trap takes precedence |
| D11 | Instantiation order | Inference, then compile-time clauses, then the non-pattern result types |
| D12 | Registry keys and type ids | From reachable code: the instantiation part in M1, the definition-check part in M2b |
| ★ D14 | Traps that depend on a compile-time parameter | The failing-instantiation rule (§3.3, `ct.trap.fail`) |
| D15 | Invocations whose non-`code` arguments name a local | A static use of every compile-time parameter |
| ★ R | The deliberate regressions and the weakening class | Accepted (§7) |

## 3. Spec text

Rules marked *(new)* or *(changed)* are given in full. §3.9 gives the
consequential edits.

### 3.1 §12.1 Compile-time parameters

- [generic.param.explicit] *(changed)* An explicit compile-time parameter is
  written with `$` (`$N: int`, `$T: type`) or declared with type `type`. It is
  passed positionally.
- [generic.param.type] *(new; replaces `generic.param.type_plain`)*
  - A parameter whose type expression is the universe identifier `type`, not
    shadowed, is a compile-time parameter, with or without `$`.
  - `T: type` and `$T: type` are the same declaration. Aliases of `type` and
    the other compile-time-only types give ordinary parameters.
  - This holds only in a function literal that is the value of a constant
    declaration (`generic.decl.form`). Elsewhere, and in function types
    (`type.fn.no_dollar`), a `type` parameter is ordinary.
- [generic.arg.comptime] *(changed)* An argument for a compile-time parameter
  must be comptime-known (E0486), except as in `generic.arg.eval` and
  `generic.late.def`.
- [generic.arg.eval] *(new)* An argument for a compile-time parameter that is
  not comptime-known, but refers to no **run-time local**, is evaluated at
  compile time. It is an evaluated position.
  - A run-time local is a variable, a run-time parameter, a result, or a
    binding that is not a constant. In a shared body it also includes the
    shared parameters and the pending local constants and bindings.
  - If the evaluation fails with E0901–E0903 and the parameter is shareable,
    the call is late (`generic.late.def`). Otherwise the failure is an error.
- [generic.inst.cache] *(changed)* A function with any compile-time parameter
  is generic.
  - A static call's instantiation is identified by all its compile-time
    arguments.
  - A late call's shared body is identified by the arguments for the
    non-shareable parameters.
  - An instantiation is checked independently of the call that first needs it.
- [generic.not_value] *(changed)* A generic function used as a value is E0807
  at the name, unless every compile-time parameter is shareable
  (`generic.def.share`). Then the name denotes the shared body. This includes
  a constant with a declared function type (`isi : fn(type) -> bool : is_int`).
  A constant without a declared type whose initialiser denotes a generic
  (`isi :: is_int`) is an alias of that generic.
- [generic.local.scope] *(changed)* A generic function or type function
  declared at block scope sees:
  - the universe and its module's scope;
  - its own parameters and locals;
  - the compile-time parameters and block-scope constants of enclosing scopes.

  These enclosing names are **captures**, taken once per enclosing
  instantiation or definition check. A captured compile-time parameter is a
  compile-time parameter of the local generic's instantiations: a call of the
  local generic depends on what its captures depend on. A reference to any
  other enclosing name (a variable, a run-time parameter, a label) is E0811.

### 3.2 §12.4 Instantiations and reachability

- [generic.req.inst] *(changed)* The compile-time clauses (those that mention
  only compile-time parameters) are evaluated once per instantiation, and
  their value is cached. The order is:
  1. inference;
  2. the compile-time clauses;
  3. the non-pattern result types.

  An instantiation whose clause is violated, or whose signature evaluation
  traps, is **invalid**: its body is not checked. Calls of it are governed by
  `ct.trap.fail`.
- [stmt.reach.static] *(new)* Code is **statically unreachable** if it is one
  of these:
  - a branch of an `if` or `if v := e`, or a clause of a `switch`, that a
    comptime-known condition or operand does not select;
  - a statement after a selected branch or clause that cannot complete
    normally (`stmt.term.def`), or that ends in `break` or `continue`;
  - a statement after a trap statement (`ct.trap.stmt`);
  - the right operand of `&&`/`||` whose comptime-known left operand decides
    it;
  - the branches, clauses and right operand of a trap statement whose
    condition or operand is not comptime-known only because of an unfolded
    dependent fold (`ct.trap.dep`).

  Statically unreachable code is never executed, and it does not count for
  `ct.only.def`. How it is checked depends on where it is:
  - **In instantiations** it is not checked (`generic.body.reach`).
  - **In non-generic bodies and definition checks** it is checked as any code
    is, compile-time evaluations included, with one exception: a trapping
    fold, a trapping evaluation or a violated clause in it is not reported.
    The affected expression, or declaration, gets the poison type, which
    absorbs without further errors.
  - **Reads:** a read of a variable in statically unreachable code of an
    instantiation, or after a trap statement, counts as a read for
    `stmt.error.unread_var` (E0502).
- [generic.body.reach] *(new)* In an instantiation, statically unreachable code
  is not checked.
- [stmt.switch.static] *(new)* When a `switch` operand is comptime-known:
  - the selected clause is the only one that is part of the program, and the
    others are statically unreachable;
  - the operand may have a compile-time-only type;
  - the clause's binding is a constant if the operand depends on a
    compile-time parameter (`ct.dep.param`).
- [stmt.if.static] *(changed)* "The other branches are checked like any
  code" becomes "The other branches are statically unreachable, and are
  checked as `stmt.reach.static` says". Added: for `if v := e` with a
  comptime-known `e`, the branch is selected by whether `e` holds a value, and
  `v` is a constant if `e` depends on a compile-time parameter.

### 3.3 §12.4 Dependent traps (D14)

- [ct.dep.param] *(new)* An expression **depends on** a set of compile-time
  parameters:
  - a compile-time parameter, inferred name or capture depends on itself;
  - an expression depends on what its operands, its arguments and their types
    depend on;
  - a type expression depends on the parameters it names;
  - a local constant, variable or binding depends on what its declared type and
    its initialiser or operand depend on;
  - an inferred compile-time argument depends on what the argument that binds
    it depends on, through that argument's type;
  - a call of a local generic depends on what its captures depend on.

  A call **depends on the caller's compile-time parameters** if any of its
  compile-time or constant arguments does.
- [stmt.eval.own] *(new)* The **own evaluation** of a statement excludes:
  - nested blocks, branches, `switch` clause bodies, loop bodies,
    `else`-clause blocks and `defer` bodies;
  - nested function literals and quotes;
  - the **excluded operands**:
    - the right operand of `&&`/`||`;
    - the message arguments of `assert`;
    - the detail operand of `return` (`err.detail.eval`).

  A `for` header, and the first evaluation of a `while` condition, belong to
  the loop's own evaluation. An excluded operand has its own evaluation.
- [ct.must.exec] *(new)* A site in a body **must execute** if it is in the own
  evaluation of a statement that must execute. A statement must execute unless
  it is:
  - in a branch, clause or loop body whose selection or iteration is not
    comptime-known (every loop body counts as conditional);
  - in an `else`-clause block, a `defer` body, an `audit` statement, a nested
    literal or a quote;
  - after a statement, in its block or an enclosing one, that terminates
    (`stmt.term.def`), or that contains `return`, `break`, `continue` or
    `else return` outside nested literals and quotes.

  A site inside an excluded operand, or in an `audit` clause, does not must
  execute. A function's clauses and signature evaluations must execute at
  every call. The walk is over the expanded, reachable code.
- [ct.trap.dep] *(new)* A **dependent trap** of an instantiation is one of the
  following, in an expression that depends on the instantiation's
  compile-time parameters:
  - a fold or a type-builtin query that traps;
  - an evaluation in an **evaluated position** that traps. An evaluated
    position is any compile-time evaluation of `ct.where.positions`, plus D10
    arguments and signature evaluations. Only a trap counts: step and heap
    limits, `#foreign`, materialisation and cycles (E0902–E0907) stay errors
    everywhere;
  - a call of a failing instantiation (`ct.trap.fail`), or a call with a
    violated constant-argument clause.

  In an instantiation, a trapping D10 evaluation that depends on its
  parameters is a dependent trap, not a late call. A dependent trap is never
  reported at its own site. It is lowered as follows:
  - **A fold of a run-time check** (arithmetic, shifts, bounds, conversions,
    `unwrap`, `cast`, `from_any`) is left unfolded, and traps as a run-time
    operation with constant operands. An expression containing it is not
    comptime-known. If a comptime-required position (`ct.required.pos`), or
    static selection (an `if` or `switch` operand, the left operand of
    `&&`/`||`), would need its value, the statement is a trap statement. For
    static selection, the branches, clauses and right operand are statically
    unreachable.
  - **A call of a doomed instantiation, or a call with a violated
    constant-argument clause,** is lowered normally: the trap happens in the
    callee.
  - **Everything else is a trap statement** (`ct.trap.stmt`): a query, an
    evaluation in an evaluated position, or a call of an invalid
    instantiation. The trap statement is the statement whose own evaluation
    contains it, or the excluded operand that contains it. A macro invocation
    whose argument traps is a trap statement at the invocation, and nothing is
    expanded.
- [ct.trap.fail] *(new)* An instantiation is **failing** if it is invalid
  (`generic.req.inst`), or **doomed** (a dependent trap must execute in it).
  Doomed is the least fixed point over instantiations, decided after all
  bodies are checked.

  The rule applies at a **boundary call**: a statically reachable call of a
  failing instantiation that does not depend on the caller's compile-time
  parameters, in a non-generic body or an instantiation. Definition checks
  are not boundaries: the instantiations report what they reach. At a
  boundary call:
  - **In an evaluated position,** the call is evaluated, and the error is what
    the evaluation reports: E0607 at the call for a violated clause, as today,
    or E0901. This report suppresses the witness report of that instantiation.
    An evaluation that does not reach the call reports nothing.
  - **Otherwise, for an invalid instantiation,** the error is E0607 at the
    first token of the call, once per such call, with a note that names the
    clause, as today. A trapping signature evaluation gives E0901 at the call.
  - **Otherwise, for a doomed instantiation,** the error is the **root
    witness's** error (E0441–E0444, E0607, E0608 or E0901) at the root
    witness's site, with the chain of causes from the reporting call.
    - It is reported once per root witness (instantiation and site), in a unit
      of its own.
    - The reporting call is the first boundary call by (display path,
      position).

  The **witness** of a doomed instantiation is its must-execute dependent trap
  chosen in this order:
  1. the first, by the order key, that is not a call of a failing
     instantiation;
  2. if there is none, the first call of an instantiation that failed at an
     earlier step of the fixed point. The chain then continues to that
     instantiation's witness.

  The order key is: statement ordinal, then compile-time operands first, then
  token offset. Two cases end the chain:
  - a violated constant-argument clause is its own witness: E0608 at that
    call;
  - a call of an invalid instantiation is a witness: E0607 at that call.

  The **root witness** is where the chain ends. It is deterministic, but it
  is not necessarily the trap that would execute first.
- [ct.trap.stmt] *(new)* A **trap statement** executes its statement in source
  order (`expr.order.ltr`, `expr.order.checks`, `stmt.assign.order`) up to the
  point where the trapping operation would be performed. That includes every
  operand evaluation, load and implicit check that source order performs
  before that point, and nothing else. It then traps, with a report fixed at
  check time (§3.8).
  - For a call of an invalid instantiation, or for a query, that point is the
    call's entry. The callee and the arguments are evaluated first, in order,
    each as far as the checker typed it.
  - Compile-time operands (type positions, constant initialisers, `#run`
    operands, D10 arguments, signature evaluations) precede every run-time
    operand of their statement, or of their excluded operand.
  - A trap statement terminates (`stmt.term.def`).
  - A trapping excluded operand traps in place of its own evaluation, only
    when it is evaluated, and does not make its statement terminate.
- [ct.known.fold] *(changed last sentence)* A fold that traps is an error
  (E0441–E0444), even in code that is never executed, except:
  - in statically unreachable code;
  - for dependent traps (`ct.trap.dep`).
- [fn.requires.const_args] *(changed)* It is unchanged, except:
  - it applies only in statically reachable code;
  - a violation in a call that depends on the caller's compile-time parameters
    is a dependent trap (`ct.trap.dep`).
- [stmt.term.def] *(added bullet)* A trap statement terminates.

### 3.4 §12.3 Type functions *(replaces the §12.3 paragraph about non-`$` parameters, and `generic.typefn.result`)*

- [generic.typefn.result] *(changed)* A function literal whose single result
  type is `type`, and all of whose parameters are compile-time parameters, is
  a **type function**.
  - Its calls with comptime-known arguments are memoized.
  - A `type` parameter of it may be shareable. A late call runs the shared
    body, is not memoized, and gives a `type` value.
  - A nominal type expression in its body makes every parameter non-shareable.
  - A function with a `type` result and a run-time parameter is an ordinary
    function, and it is compile-time-only (`ct.only.def` 1).

### 3.5 §12.4.2 The definition check: the sharing rules *(M3)*

The definition check (`generic.def.check`, `generic.def.pending`,
`generic.def.rtdep`, `generic.def.select`) is in the spec, §12.4.2, since
M2b. The sharing rules follow; M3 adds them to the spec.

- [generic.def.static] A **static use** of a compile-time parameter `p` is one
  of these:
  - (a) an expression pending on `p` in a comptime-required position. The
    exceptions, which cover only the position itself and not the positions
    nested in it, are:
    - the initialiser of a local constant or constant binding, and a `#run`
      operand, if it has no run-time dependence and no `#system`;
    - an argument of a §13.7 type builtin;
    - a compile-time clause;
    - an argument for a shareable parameter of another generic;
  - (b) a reference to `p`, or to a local constant pending on `p`, from a
    nested function literal or local generic;
  - (c) an invocation or `#insert` that the scan does not expand. This is a
    static use of every compile-time parameter;
  - (d) an occurrence of `p` in the signature's types;
  - (e) in a type function, a nominal type expression in its body. This is a
    static use of every parameter.
- [generic.def.share] A compile-time parameter is **shareable** if it is a
  `type` parameter, the scan records no static use of it, and every argument
  the body passes for it to another generic is for a shareable parameter. This
  is the greatest fixed point over (generic, parameter) pairs.
- [generic.def.scan] The **sharing scan** decides `generic.def.static` and
  `generic.def.share`.
  - It resolves names and tracks dependence through names. Where it cannot
    decide run-time dependence without types, it assumes it, which errs
    towards "not shareable". The scan reports no E0486.
  - It evaluates nothing, except the invocations and `#insert`s whose
    non-`code` arguments name no local. Those are expanded once for the
    definition, in the generic's module context, and their expansions are
    scanned.
  - It runs on demand, over the strongly connected component of generics whose
    verdicts depend on each other.
  - A generic whose `type` parameters all occur in its signature is not
    scanned.
  - A need for a verdict through an expansion in progress is E0907
    (`ct.cycle.report`).
- [generic.def.shared] A generic with a shareable parameter has a **shared
  body**, a **partial instantiation**, per combination of arguments for its
  non-shareable compile-time parameters.
  - The non-shareable parameters are bound. Conditions over them alone are
    static, and clauses over them alone are evaluated at the late call.
  - The shareable parameters are run-time parameters of type `type`. A clause
    that mentions any of them is checked when the call executes.
  - Local constants and bindings pending on a shareable parameter are immutable
    locals. `#run e` with such an `e` is `e`.
  - A shared body is compile-time-only.
- [generic.late.def] A call is **late** if, for some compile-time parameter,
  the argument refers to a run-time local, or if D10 made it late.
  - Every late argument must be for a shareable parameter. Otherwise the call
    is E0486 at the argument, with the reason and its chain: "parameter `t` of
    `f` is not shareable: it is passed to `g`'s `u`, which is used as a type at
    …".
  - A late call runs the shared body, and its type is the shared body's result
    type.
  - A late call is never subject to `ct.trap.fail`. A failing partial
    instantiation traps when executed (E0901 at compile time).

### 3.6 §13.1 Comptime-required positions *(new)*

- [ct.required.pos] A **comptime-required position** is a position that one
  of the rules below requires to denote a type or to be comptime-known. Each
  listed rule carries the note "(a comptime-required position,
  `ct.required.pos`)". A new rule of this kind must be added here.
  - **Denote a type:**
    - `type.expr.position`;
    - the first operand of `cast`, `truncate`, `bitcast` and `from_any`, and
      the type operand of `any_is` (`expr.conv.table`, `generic.any.from`);
    - selection through a type (`expr.select.kinds`,
      `expr.select.type_names`);
    - `expr.implicit.expected`;
    - `stmt.switch.any`.
  - **Be comptime-known:**
    - `type.array.len`, `type.enum.values`, `stmt.switch.values`;
    - the `[N]u8` array operand of `expr.conv.bytes`;
    - `decl.const.comptime`, and `#run` operands (`ct.where.positions`);
    - `ct.build.option`;
    - `ct.registry.def` (`static_id` keys, and the type of `static_count` and
      `static_at`);
    - `decl.tag.value`;
    - `macro.call.args` (non-`code` arguments, including those with
      `#system`), and `macro.insert.operand`;
    - `lint.enable`;
    - `generic.arg.comptime` for non-shareable parameters.
- *Note:* the arguments of the §13.7 type builtins are not comptime-required:
  they are computed on execution when not known.

### 3.7 §13 Compile-time-only code

- [ct.where.positions] The second bullet becomes "every expression in a type
  position, and every argument for a compile-time parameter that refers to no
  run-time local (`generic.arg.eval`)".
- [ct.known.def] "a `$` parameter" becomes "a compile-time parameter (in an
  instantiation)".
- [ct.once] Expansions happen once per instantiation (including partial ones)
  and once for the definition.
- [ct.once.calls] *(new)* Only type-function calls with comptime-known
  arguments are memoized.
- [ct.typeinfo.known] *(changed)*
  - With comptime-known arguments, the builtins are comptime-known.
  - With other arguments they are computed when executed, which happens only
    at compile time (`ct.only.def` 2).
  - A query on a type whose definition or layout is incomplete is not folded
    in an instantiation. The instantiation is retried, and the evaluation that
    needed it reports E0907 at its own site.
- [ct.registry.def], [generic.any.ids] *(changed)* These apply to non-generic
  bodies, the non-pending parts of definition checks, the statically reachable
  code of instantiations, and expansions. An unknown type gets no id.
- [ct.only.def] *(new; replaces `ct.only.fn` and `ct.only.body`)* A function
  (non-generic, an instantiation or a shared body) is **compile-time-only** if
  its code, outside compile-time positions and statically unreachable code,
  and not counting comptime-known values, does one of these:
  1. it has a run-time parameter, result, variable, non-constant binding or
     expression of a compile-time-only type;
  2. it calls a type builtin with an argument that is not comptime-known;
  3. it calls, or uses as a value, a compile-time-only function;
  4. or it is a type function, or a function of `std/ast` or `std/lint`.

  This is the least fixed point over calls, computed with purity after
  checking. In a compile-time-only function, compile-time-only values are
  permitted everywhere.
- [ct.only.runtime] *(replaces today's `ct.only.runtime`)* The run-time roots are `main`, the test bodies and
  `#export` [later].
  - A root with point 1 or 2 is E0485, located as in `type.type.no_runtime`.
  - A root that calls or uses a compile-time-only function is E0485 at the
    call or name, with the chain to the first cause, and the `::` hint for a
    comptime-known initialiser.
  - A materialised value holding a compile-time-only function is E0906.
  - Lowering asserts that no compile-time-only value is materialised into the
    program.
- [fn.variadic.any] Unchanged: a `type` value passed to `..any` is E0485 in
  every function.

### 3.8 §17 Reports of trap statements *(new rules)*

Unfolded folds, and normally lowered calls, report exactly as today.

- [trap.report.query] A failing type-builtin query (kind `requires`):
  ```
  trap: requires: precondition failed
    at <first token of the builtin call> in <containing function>
    condition: <the requirement>
  ```
  The requirement is one of:
  - `type_info(T).record != none`, `.enumeration`, `.tagged` or `.function`,
    for `field_info`, `member_info`, `variant_info` and `param_info`;
  - `0 <= i && i < N` for an index out of range.

  There is no `called from` line.
- [trap.report.clause] A call of an instantiation whose compile-time clause is
  violated (kind `requires`) gives exactly today's entry report:
  ```
  trap: requires: precondition failed
    at <first token of the clause> in <callee display name, e.g. main.sum(f64)>
    condition: <clause text>
    called from <first token of the call>
  ```
- [trap.report.eval] A trapping constant, `#run`, type-position, D10 or
  signature evaluation gives the report that its compile-time trap had. Its
  fields are:
  - the kind and message of the original trap, with each `%` in the message
    written as `%%`;
  - the location and condition of the innermost compile-time site;
  - the display name of the innermost function;
  - then the compile-time `called from` lines, and a last
    `called from <first token of the statement>`.
- [trap.report.query.computed] *(new)* A failing query computed on execution
  (a late call, a shared body, a run-time index) reports in the same form as
  `trap.report.query` (E0901 at compile time, with that report). So a failing
  query has one text, whether it was static or late.
- A type-position call of an invalid instantiation uses `trap.report.clause`.
- [trap.loc.rules] *(added rows)* A type-builtin query: the first token of the
  call. A trap statement: as in the three rules above.
- [trap.report.condition] *(added)* The condition line is also present for
  `trap.report.query`, and for `trap.report.eval` when the original trap had
  one.

**Implementation:**

- The trap uses the existing `trap` op with `has_fmt`, with one `Site`
  display-name override, and `notes` for the `called from` lines.
- cgen and native need no change of their own. `backend.site_text` applies
  the override for both (about 2 lines), and `ir.Site` gains one `Span` field.
- The interpreter's `raise` (`interp/trap.w:103–104`) takes the frame caller
  only for sites without `has_fmt`, and honours the override.
- The checker records `it.trap_site` and the message before `interp.reset`.

### 3.9 Consequential edits *(§3 is complete only with these)*

- [type.type.no_runtime] *(changed)* `type` and the other compile-time-only
  types (§13.9) have values only at compile time.
  - In a run-time root (`ct.only.runtime`), outside compile-time positions, it
    is an error (E0485) to have a variable or binding of such a type, a call
    whose result has one, or any other use of such a value that is not
    comptime-known. It is located:
    - for a variable whose type is written, at that type expression;
    - for one whose type is inferred, at its initialiser value;
    - for a binding, at its name;
    - for a call, at the call;
    - otherwise, at the expression.
  - In any other function, such a use makes the function compile-time-only
    (`ct.only.def`).
- [code.type.ct_only] "Using a `code` value at run time is an error (E0485,
  located as for `type.type.no_runtime`)" becomes "… in a run-time root …;
  elsewhere it makes the function compile-time-only".
- [fn.literal.scope] "`$` parameters of an enclosing generic function" becomes
  "compile-time parameters of an enclosing generic function".
- [fn.requires.ct_params] "mentions only `$` parameters" becomes "mentions only
  compile-time parameters". "A violation is a compile error at the call
  (E0607 at the first token of the call, §12.4)" keeps its location, and
  gains "unless the call depends on the caller's compile-time parameters
  (`ct.trap.fail`)".
- [ct.typeinfo.def] "with comptime-known arguments a violation is an error at
  the call (E0444)" gains "except as in `ct.trap.dep` and
  `stmt.reach.static`".
- [generic.body.per_inst] Its first sentence becomes "The statically
  reachable code of the body is checked per instantiation
  (`generic.body.reach`), in addition to the definition check
  (`generic.def.check`)". The second sentence (errors at their location, with
  the instantiation chain) stays.
- [type.fn.generic_value] "Generic functions are not values (E0807)" becomes
  "Generic functions are values only as `generic.not_value` says".
- [stmt.error.unread_var] gains "A read in statically unreachable code of an
  instantiation, or after a trap statement, counts (`stmt.reach.static`)".
- [generic.inst.depth] "every instantiation's body is checked in full" becomes
  "every instantiation's reachable code is checked".
- [std.meta.api] becomes "Calls with a constant type are specialised, and may
  run at run time. Calls with a computed type run at compile time
  (`generic.late.def`)".
- **The `std/ast` interface paragraph** (§24): "compile-time-only
  (`ct.only.fn`)" becomes "compile-time-only (`ct.only.def` 4)".
- [fn.variadic.not_ct] unchanged (`..type` is E0615). `generic.param.type`
  does not mention variadics.
- [ct.only.opt] "compile-time-only functions" now refers to `ct.only.def`.
  [ct.only.lowered] is unchanged.
- [type.fn.no_dollar] gains "a `type` parameter in a function type is an
  ordinary parameter".
- [expr.order.ltr], [expr.order.checks], [opt.trap.motion],
  [err.detail.eval]: **no change.** `ct.trap.stmt` keeps source order, and the
  detail operand is an excluded operand.
- [ct.known.fold], [fn.requires.const_args]: their "even in code that is never
  executed" no longer covers statically unreachable code (§3.2, and the
  relaxation in §7).
- **Appendix C:**
  - E0486 gains `generic.late.def`, `generic.def.rtdep` and `ct.required.pos`,
    and drops `ct.only.body` and `ct.typeinfo.known`;
  - E0485 gains `ct.only.runtime`;
  - E0441–E0444, E0607, E0608 and E0901 gain `ct.trap.fail`;
  - E0807 becomes "a generic function with a parameter that is not shareable,
    used as a value".
- **Appendix E:**
  - retire `generic.param.type_plain` (→ `generic.param.type`), and `ct.only.fn`
    and `ct.only.body` (→ `ct.only.def`);
  - repoint `type.fn.no_type_result` to `generic.typefn.result` and
    `ct.only.def`;
  - repoint `generic.param.type_needs_dollar` to `generic.param.type`.
- **The grep in M3:** `ct.only.fn`, `ct.only.body`, "compile-time-only
  signature" and "`$` parameter", across the spec, std comments and the
  tutorial. Every hit about `type` parameters is edited.

### 3.10 What the user sees: static and late calls

| | static call (constant type) | late call (type in a variable) |
|---|---|---|
| parameter occurs in the signature | yes | E0486 |
| parameter used as a type, a `$` or non-shareable argument, a `static_id` key, a macro argument, or from a nested literal | yes | E0486, naming the use |
| other compile-time arguments of the call | constant | must still be constant (`type_tag(u, Label)` is fine) |
| type queries | folded | computed when executed |
| a trap or clause failure for this type | a compile error where ordinary code reaches the call (statically reachable), directly or through generic calls that must execute; under a run-time guard in generic code, a trap when executed | traps when executed |
| constants and `#run` in the body | once per instantiation, while checking | on every execution |
| type errors in the body | reachable code, with the chain, plus the definition check | the definition check and the partial instantiation |
| purity | of the reachable code | of the whole body |
| aliases (`isi :: is_int`) | `isi(int)` is specialised | `isi(u)` is late |
| type-growing recursion (`f([1]t)`) | bounded by E0890 | cannot be written |
| a D10 argument whose evaluation traps | — | late if the parameter is shareable, otherwise E0486 |
| value use (`h := f`) | — | the shared body if every compile-time parameter is shareable, otherwise E0807 |
| runs at run time | if nothing compile-time-only is reachable (E0906 applies) | never |

The rule for the user:

> A constant type is specialised: it can be used as a type, and the function
> may run at run time. A type in a variable is a value: it can be passed only
> to parameters that use it as a value, and the compiler names the use that
> prevents it.
>
> A trap or failed `requires` for a particular type is a compile error where
> ordinary code reaches it. Inside generic code, behind a run-time condition,
> it is a run-time trap.

## 4. Cost in w1 (±25%)

| Item | Net lines | M |
|---|---|---|
| TD-C25 fix | 20 | M0 |
| Reachability (checker and lowering), static `switch` with union `Val` tags, constant bindings | 140 | M1 |
| D11, D10 (E0486 on a trap), incomplete queries with retry | 55 | M1 |
| `ct.must.exec`, `stmt.eval.own`, with the `else if` and labelled-loop cases | 35 | M1 |
| D14, broken down: | | |
| • unfolded folds, with the unfolded-trap mark (45) | | |
| • `dep_scan`, by name and then `a_sym` (45) | | |
| • dependent-trap sites, including the `run_typefn` and signature capture (40) | | |
| • failing instantiations: the worklist, edges, witness and order key, cause chains, per-instance rollback, report dedupe and units (75) | | |
| • trap statements in source order: the prefix walker with `place()`, excluded operands, the lowering mark sites (120) | | |
| • the report path: `trap.report.eval` fields, the site override in `backend.site_text` and the interpreter's `raise`, query-text alignment (75) | | |
| • `req_bad` as a value cache (10) | | |
| **D14 total** | 410 | M1 |
| Dead non-generic code checked without reporting traps (poison) | 15 | M1 |
| E0502 name scan | 10 | M1 |
| Type-id table dump, and the M1 part of D12 | 20 | M1 |
| Two `kind: test` files for cgen and native | 0 (tests) | M1 |
| **M1 total** | **≈ 700** | |
| Definition check behind `--def-check=report`: pseudo-instance, the 22 sites, pending sets, unknown types, `rtdep`, side effects discarded, the report format | 350 | M2a |
| Aggregation script, outside `compiler/` | 20 | M2a |
| Enabling: erroneous generics silent, the check at the top of `check_inst_body`, keys and ids, lint views. Rule adjustments are re-estimated at M2a's stop | 70 + ? | M2b |
| Sharing scan | 300 | M3 |
| D15, pseudo-instance on demand | 25 | M3 |
| Assertions (`assert_not_shared` and the verdict) | 30 | M3 |
| Per-parameter sharing | 70 | M3 |
| Late calls, shared-body lowering, late paths for type functions and tags, `..any`, `ct.only.def` and `ct.only.runtime`, the rest of the r2 base (recounted: the ≈ 445 not in M2) | 445 | M3 |
| Pending locals, aliases, local captures | 60 | M3 |
| D10 late-on-trap, type-position split, materialisation assert | 30 | M3 |
| Removed | −170 | M3 |
| **M3 total** | **≈ 790** | |
| **Total** | **≈ +1 950**, ±25% (M2b's rule adjustments are extra) | |

Performance targets:

- M2a: under 5% of check time for w1, under 15% for a small program.
- M3: derive and lint timing within 10% of today.
- If a target is missed: stop and ask the user. Record the numbers in the
  commit message and `docs/tech-debt.md`.

## 5. Milestones

**Gate for every milestone.** On its own, each milestone passes
`make check` and `make bootstrap-check`. It runs `bootstrap-update` where the compiler's output
changes. Its changed expected files are **exactly** those listed for it, and
the tech-debt slot follows it. Retake the counts of §7.3 at the start of each
milestone.

**Test sources.** The test names below are the counterexample programs of
the design reviews, in the ctfn design archive (outside the repository),
`r2/`–`r6/`, under `review-sem/` and `review-cost/`, with a `README.txt` of their expected
results. Copy them into `tests/conformance` with a rules header, and use
`kind: test` files for the run-time trap cases.

### 5.1 M0: the TD-C25 crash (≈ +20)

- **Scope:** `lower/lexpr.w:350`. A local constant whose evaluation holds a
  `type` crashes the lowerer.
- **Acceptance:** `crash_min` (below) becomes a conformance test. It gives
  E0485 at 2:29 (`u := int`), and TD-C25 is closed in `docs/tech-debt.md`.
  ```
  b :: fn(t: type) -> int { return 1 }
  run_b :: fn() -> int { u := int; return b(u) }
  a :: fn() -> int {
      K :: run_b()
      return K
  }
  N :: a()
  main :: fn(sys: *System) -> int { return N - 1 }
  ```
- **Changed outputs allowed:** none, other than the new test.
- **Docs:** `docs/tech-debt.md`.

### 5.2 M1: reachability and D14, for today's `$` generics (≈ +700)

- **Scope.**
  - **Spec:** §3.2 and §3.3, the rules of §3.7's `ct.typeinfo.known`
    (incomplete queries, retry), and §3.8. `ct.dep.param` is self-contained
    in M1. `stmt.reach.static` refers to today's `ct.only.body` until M3.
  - **Checker and lowering:**
    - static reachability, and the static `switch` (with union `Val` tags);
    - constant bindings that depend on a compile-time parameter;
    - the checking of dead non-generic code, with the poison type;
    - the E0502 read scan;
    - `ct.must.exec` and `stmt.eval.own`;
    - dependent traps, failing instantiations and trap statements in source
      order;
    - the report forms.
  - **Other:** D10 (E0486 when the evaluation traps; a late call comes in
    M3), D11, and the instantiation part of D12.
  - Items I1–I14 of §8.
- **Acceptance.**
  - Only the changed outputs listed below.
  - The type-id dump (I13) is compared, and recorded in the commit.
  - The M1 tests pass. The two `kind: test` trap files pass on the
    interpreter, on cgen (through `c_smoke.txt`) and on native.
  - std and w1's source are unchanged.
- **Changed outputs allowed:**
  - `12-generics/generic_errors.diag`: the E0890 line (18:16) goes;
  - `any_ids*.stdout`, and `bootstrap/w1.c`'s type table, only if the dump
    shows a shift. Each such file is listed in the commit.
- **Unchanged, and to be confirmed:**
  - `06-declarations/init_alloc_not_zeroable` (E0607 stays at 8:16);
  - the 17 `13-comptime/fold_*` tests;
  - `type_info_incomplete`, `type_info_accessor_trap`;
  - `09-functions/generic_requires_at_call_site`;
  - `compiler/tests/golden/cycle.out`.
- **Tests (about 45).**
  - **Compile errors at today's places:** `clause_chain` (E0607 at
    `sum(xs)`, with the chain), `fold_unguarded` (E0444), `loop_constraint`
    (E0607 at 12:24), `nongen_clause_guard` (14:32), `typepos_nongen`,
    `constarg_witness` (E0608 at the call), `d10_vs_dep` (E0901 with the
    chain).
  - **Run with `deep` false, and trap with `deep` true** (in the `kind: test`
    files): `fold_guard_runtime`, `clause_guard`, `clause_guard_inferred`,
    `constarg_clause_guard`, `helper_guard`, `helper_constarg`,
    `helper_clause`, `clause_body`, `clause_typepos`, `d14_const`,
    `clause_result`, `local_generic_capture`, `macro_arg_dep`.
  - **Ordering and termination:** `term_branch` (with `else if`),
    `term_defer`, `else_clause_guard`, `assert_msg_guard`, `detail_operand`,
    `&&` with a trapping right operand, a trap before and after
    `if x { return }`, `d16_order` (the bounds trap is reported),
    `invalid_call_args` (the argument's output appears), `assign_order`.
  - **Static selection:** `static_cond_unfolded`, `neg_len_guarded`, the
    static `switch`, D11 with a clause that guards a result type.
  - **Reports:**
    - `eval_vs_doomed` and `eval_and_call`: one E0901 each;
    - `shared_witness`: one report;
    - two boundary calls of one invalid instance: two E0607s;
    - the forms: a cross-module clause, `%` in a message, a query, an eval.
  - **Dead code and reads:** `dead_fold`, `dead_typepos` (checked, no error),
    `fold_guard_dollar`, `bind_fold`, `bind_fold_switch` (they run);
    `unread_dead_branch` (runs); `unread_after_trap`.
- **Docs:**
  - `docs/spec.md` (the M1 rules);
  - `docs/ir.md` (trap statements, the site's `Span` override);
  - `compiler/tests/c_smoke.txt` (2 lines);
  - `docs/roadmap.md`.
- **As built** (recorded after M1):
  - **Size:** +1758 / −197 lines in `compiler/src` (1323 added lines
    without comments and blanks), against ≈ +700, after four reviews'
    fixes and simplifications (before them +1615 / −108).
  - **Moved to M3:** the `stmt.switch.static` bullet "the operand may have a
    compile-time-only type". It would drop `type_info_runtime`'s E0485 at
    13:12, which M1 may not change; M3 rewrites that test anyway.
  - **D10** (`generic.arg.eval`) applies to `$` type arguments only (E0486
    on a trap). A `$` value argument that traps stays E0901, as today: D4
    leaves computed `$n: int` arguments out of scope.
  - **I2:** marks live in one map keyed by (file, node, instance)
    (`Checker.marks`), not in the instance's `a_val`: `a_ty[s]` of an
    `or_else` statement is already in use. The map also records the clause
    that a static switch selects, which the lowerer reads.
  - **I5** is not needed: there are no retries. A query of an incomplete
    type is E0907 at the query, in an instantiation or type-function body
    as anywhere (`ct.typeinfo.complete`); no program was found where
    checking the instantiation again later would have succeeded, and
    reporting at the evaluation instead left a silent path through type
    functions checked during declaration resolution.
  - **Clauses and signatures** of an instantiation are evaluated in its
    own annotation set. This also fixed TD-C37 (stale compile-time
    evaluations in a generic's signature), now deleted; its programs are
    the tests `sig_stale_length` and `sig_stale_typefn`.
  - **An invalid call in a signature or compile-time clause** of an
    instantiation makes that instantiation invalid in turn, whichever call
    created it (`ct.trap.fail`): a dependent call is then a trap
    statement, a boundary call reports E0607 at the call, and one in
    statically unreachable code reports nothing. (Today the error is
    reported inside the signature, at the inner call.)
  - **Dependence** (`ct.dep.param`) is decided per local at its
    declaration (a symbol flag), so finding it is linear in the body; a
    call depends on the instantiation only through its arguments for `$`
    parameters or parameters whose type is a pattern, and a failing
    constant-argument clause only through its known arguments.
  - **Contract clauses** each have their own evaluation context: a
    dependent trap in a run-time `requires` or `ensures` clause becomes a
    trap statement in place of the clause's check.
  - **Tests** differ from the list above:
    - the std/meta cases (`clause_guard`, `constarg_clause_guard`,
      `helper_constarg`, `helper_clause`) cannot trap at run time while
      std/meta's `t: type` functions are compile-time-only; the guard test
      runs them with `deep` false through constants only;
    - `local_generic_capture` uses a non-generic inner function (a local
      `$u` generic that sees `T` is E0811 until M3);
    - `constarg_witness` keeps today's extra E0485 at main's call;
    - "two boundary calls of one invalid instance" uses two functions
      (`diag.report.per_unit` shows one E0607 per function);
    - `clause_guard_inferred` is the guard test's "inferred clause" case.
  - **E0607** keeps today's text, with no note naming the clause; the
    chain lines of a witness report read `in X, called at P`.
  - **Checking state** that M1 adds lives in one struct (`CkMode`, with
    the statement state in `FnCtx`), saved and reset together at every
    nesting boundary; `check/trap.w` has the table.
  - **std/errors and std/log** emit fewer typedefs and call sites in C:
    `if s := S` in `errors.show_one` is now a static selection. Their
    outputs are identical.
  - **D8:** only an `if` binding (and a switch) of a comptime-known
    optional is a constant; a `while` binding stays a variable.
  - **Termination** (`stmt.term.def`) is unchanged outside instantiations:
    a static `if` terminates only if both branches do. An instantiation
    does not check the excluded branch, so there the selected one decides.

### 5.3 M2a: the definition check, report-only (≈ +370)

- **Scope.** The definition check (§3.5) behind
  `--def-check=report`. The flag is off by default, and absent from
  `usage.out`.
  - It includes the pseudo-instance, pending sets at the 22 comptime sites,
    unknown types and `generic.def.rtdep`.
  - It runs after checking, and discards its side effects, including queued
    instances (I15).
  - Its output is one line per report,
    `path:line:col: code: generic: pending={…}: expected-pending={…}: message`,
    with exit status 0.
  - The aggregation script (I16) is part of the scope.
- **The corpus run:** std, w1's closure, and every conformance program, with
  its timing.
- **Acceptance.**
  - Every report is classified by §6's procedure.
  - Counts, timing and witness paths are recorded in `docs/tech-debt.md`.
  - The tree is green, and std is untouched.
  - The stop point of §6 is evaluated.
- **Changed outputs allowed:** none.
- **Tests:** a report-mode driver test, covering the format and the exit
  status.
- **Docs:** `docs/tech-debt.md` (the M2a record).
- **As built** (recorded after M2a):
  - **The record** is TD-C40 in `docs/tech-debt.md`. The first corpus run
    was incomplete: three valid programs aborted in the lowerer with the
    flag (hiding the checks of 92 generics) and the script discarded
    stderr and exit status; it also counted two false positives (E0513 in
    `13-comptime/reach_static_return`) as latent. The rerun after the
    review: 1569 programs, none changed by the flag but for its report
    lines, 18 distinct reports, all latent (8 without a pending name, 10
    with a witness test, `12-generics/defchk_witness_*`), 0 false
    positives after the rule adjustment below; 2.2% of check time for w1
    and under 7% for small programs. The stop point was not reached.
  - **The pseudo-instance** is an `Inst` outside its generic's list (made
    by `new_inst`, shared with `instantiate`), with every compile-time
    name bound to V_DEFER: a `type` name and a `$T` pattern name are
    unknown types (T_UNKNOWN), `[$N]` is an `int`, an argument `F($x)` of
    a type function is of unknown type, a `$` parameter has its declared
    type. Its body is checked by `check_inst_body` with `ibody` off.
  - **Pending sets** are bit sets over the generic's names, one per local
    of the check (`dc_set`, where `set_dep` and the parameters are
    declared; a compile-time local of the check without one is pending on
    every name), and an expression's is the union over the names it uses
    (`pend_mask`; a function literal is pending on every name). A pending
    evaluation is not run: `ct_run` gives V_DEFER (or fails silently for
    code and calls).
  - **The sites** mostly absorb pending values (V_DEFER) and types
    (T_UNKNOWN) as they are, but some needed code: three sites that read
    a value's bits (`build_option`, `static_id` keys, `#insert`) treat
    V_DEFER as unknown; a macro or constant call whose function, or an
    argument, is a function of the check (a local function, a function
    literal) is pending (`dc_pending`, `dc_local_fn`), and such a function
    binds a generic's parameter to V_DEFER (`gen_bind`); inference and
    binding in the generic context of a call made by the check know it
    (`dc_here`, `CkMode.dc_gen`); an unknown expected type binds a result
    pattern (`infer_expected`).
  - **Side effects** (I15): `DcSnap` records the channels' lengths before
    the checks and `dc_rollback` truncates them after; the instantiations
    made during the checks are detached from their generics and retired,
    not reused, so the expansions, marks and constant-call cache keyed by
    their ids stay apart. Not rolled back: new types (`c.tt`, `ctonly`;
    `type_inst` is detached), symbols, values, expansions, marks, lints
    and tags. The flag belongs to `w1 check` only, so nothing is lowered
    or expanded afterwards. M2b, which runs the check inside compiles,
    must roll these back too or key them by the pseudo-instance.
  - **Rule adjustments:** one, `generic.def.select` (§3.5, §5.4), after
    the review of the first run. D8 (pending constant bindings of
    `if v :=` and union switch clauses) was implemented for definition
    checks after the first corpus run; it needed no rule adjustment.

### 5.4 M2b: the definition check enabled (≈ +70, plus the rule adjustments from M2a)

- **Scope.**
  - The rule adjustments decided at M2a (below).
  - Fixes for the latent errors, in code the old `bootstrap/w1.c` accepts.
  - Erroneous generics are silent.
  - The check runs at the top of `check_inst_body`.
  - Registry keys and ids from definition checks, and lint views.
- **The rule adjustments from M2a.** One, `generic.def.select` (§3.5):
  in the definition check, the checks that depend on which branch a
  pending `if` or `switch` takes assume the most favourable branch. It is
  implemented, report-only, in M2a (`dc_pend_sel`, `FnCtx.pend` and
  `pterm`, `Loop.pend`). The survey of the branch-dependent checks:
  - termination (`stmt.term.def`, E0513 `stmt.term.missing`, E0527
    `stmt.else.leaves`): adjusted, as above;
  - a loop's completion through `break` (`stmt.term.def`): adjusted;
  - E0502 (`stmt.error.unread_var`): a definition check checks every
    branch, so it counts more reads than an instantiation, except in the
    invocations and `#insert`s it leaves unexpanded because they are
    pending: adjusted in M2b, their operands' reads count (`skip_reads`
    over the invocation, in `expand`);
  - the traps and violated clauses that dead code does not report
    (`dead_silent`: E0441–E0444, E0607, E0608, E0901): missed by the M2a
    survey, adjusted in M2b; under a pending selection a binding that
    does not select them avoids them, so the check does not report them
    (`err_added`, `CkMode.psel`, which, like `dead`, reaches the local
    functions and function literals declared there), and the construct
    absorbs as in dead code;
  - exhaustiveness (E0516, `stmt.switch.exhaustive`): a pending case
    value may be any one member, so a `switch` on an enum, union or `bool`
    is exhaustive in the check if its pending values are as many as the
    members its known ones leave (adjusted in M2b); an integer switch
    never is; duplicate cases skip pending values;
  - unreachable code: W reports none, and a pending selection never makes
    code statically unreachable (`stmt.reach.static`);
  - definite assignment: W has none (a variable without an initialiser
    is zero, `decl.init.zeroable_var`);
  - `else return` (`stmt.else.return`): it does not depend on a branch;
    its block's termination is E0527, above;
  - `ct.must.exec`, `stmt.eval.own` and the E0502 read scan of skipped
    code are instantiation-only (`ibody`).

  M2b's review found the three M2b adjustments above and two more false
  positives, removed by adjusting `generic.def.pending` and
  `generic.def.rtdep` (As built, below). The adjustment is conservative, and misses some reports every
  instantiation makes, recorded in TD-C40: an infinite loop whose every
  `break` is under a pending selection (`while true { if K { break }
  else { break } }`) counts as not completing, though it always does.
- **Acceptance.**
  - Zero false positives in the corpus.
  - A report that is new in M2b is classified by the same procedure, and a new
    false positive is a stop-and-ask.
  - The M2b tests pass. Green.
- **Changed outputs allowed:**
  - `12-generics/any_ids_absolute.stdout` (ids, if they shift);
  - the latent-error fixes from M2a's list, each by path in the commit.
- **Tests:**
  - a definition-check error in an uninstantiated generic, and the
    suppression of instance errors;
  - the recursive-generic diagnostic order;
  - `const_loop_var` (E0486);
  - `rtdep_len`, `rtdep_check` and `len_pending` (they run);
  - a registry key in an unreachable branch.
- **Docs:** `docs/spec.md` (§3.5 without the sharing rules);
  `compiler/README.md` (the definition check).
- **As built** (recorded after M2b):
  - **The check** (`check/defchk.w`): `def_check` makes the
    pseudo-instance (`Inst.def`) and checks its signature and body with
    `check_inst_body`, at the top of the first real `check_inst_body` of
    its generic, and `def_checks` after the test and constant-call phases
    for the generics nothing instantiated. A generic with an error is
    `DEF_BAD`: `instantiate` gives an erroneous use, and the bodies of its
    instances made before are not checked. The chain of a check's error
    stops at the pseudo-instance, so it has none (`inst_chain`); the same
    error of a nested instantiation is then merged with it.
  - **Side effects,** without truncation (which is wrong inside compiles):
    the check's code is flagged `F_DEFCODE` (the pseudo-instance, its
    local functions and their instantiations) and is never lowered, run or
    queued; it records no call edges, preqs, compile-time-only uses,
    material uses or constant calls; its function literals are checked
    inline, as in any body, but never run; its local nominal types are pending on every name (`dc_decl_mask`), so
    they get no ids; case tags pending on a name are skipped. The rest is
    the program's, as D12 wants: the real instantiations it makes with
    known arguments, its registry keys (`13-comptime/registry_def_check`)
    and the ids of the types its annotation set names (`Inst.prog`).
    Expansions and marks are keyed by the pseudo-instance's id, and
    `w1 expand` does not list the check's.
  - **A value holding a function of the check is pending** (M2b review):
    a local function or function literal of the check, also inside a
    folded struct, optional or union (`dc_code_val`), would otherwise
    reach a real instantiation, a macro or a type function that runs it,
    and crash the lowerer or register keys from code that never runs.
    `ct_value` treats such a value, and any folded value whose pending set
    is not empty, as pending; `gen_bind` and `dc_pending` use the same
    test; `lower` refuses `F_DEFCODE` functions as a backstop.
  - **`generic.def.rtdep`** (`dc_rtdep`, `ct_value`, the array length and
    local constant sites): a pending value where a comptime-known one is
    required is E0486 if `ct_scan` finds a read of a run-time local;
    `type_of`, and `len` of a value of unknown type (which is pending, not
    run-time), read only types, and a subexpression that is already
    comptime-known (`len` of a local array or of an array field, M2b
    review) reads no local. This also closes M2a's miss `K ::
    helper(y)`.
  - **The four fixes M2a gated on definition checks** are ungated (no
    output of the suites changed): an unknown expected type binds a result
    pattern (`infer_expected`); an unknown binding has an unknown type
    (`gen_bind`); a pending type name is a type (`sym_opnd`); a variant
    query of a V_DEFER value is V_DEFER (`select`).
  - **`--def-check=report`** is removed, with its golden test and
    `DcSnap`/`dc_rollback`: the check is always on. M2b's corpus run
    compared the diagnostics of a compiler without the check with one with
    it; then `tools/defcheck_corpus.sh` was deleted (it is in M2b's git
    history; TD-C40).
  - **Lint views** (`std/lint` `expr_type` of code in generic bodies) are
    not given the definition checks' types: they are moved to M3, since
    they change `24-lint/view_expr_type` and `switch_else`, which are not
    allowed outputs of M2b.
  - **Tests:** `12-generics/def_check_error`, `def_check_recursive`,
    `def_check_reports`, `def_check_accepts` (the report-mode golden,
    converted), `const_loop_var`, `rtdep_len`, `rtdep_check`,
    `len_pending`; the M2b review's reproducers `def_code_*` (values
    holding the check's functions), `def_sel_*` (traps and clauses under a
    pending selection; `def_sel_literal` is still an error),
    `def_rtdep_len_*`, `def_unread_macro*`, `def_case_pending`,
    `def_case_pending_short`;
    `13-comptime/registry_def_check`; the golden transcripts
    `compiler/tests/golden/def_check` and `def_check_expand`.
  - **The corpus run and the timing:** TD-C40.

### 5.5 M3: the model (≈ +790)

- **Scope.**
  - `generic.param.type`, and the sharing scan (`check/scan.w`), with D15.
  - Partial instantiations (`Inst.shared`), late calls and shared bodies.
  - Pending locals, value uses and aliases, and local captures.
  - The late paths of type functions and of the `ast.*_tag` readers.
  - The `ct.required.pos` tags and the assertions (I17).
  - `ct.only.def` and `ct.only.runtime` (retiring `F_CTSIG`, `sig_ct_only`
    and `ct_use(-1)`).
  - D10 late-on-trap, and §3.9 with its grep.
  - From M1: the `stmt.switch.static` bullet "the operand may have a
    compile-time-only type" (with `type_info_runtime`'s rewrite below).
- **Acceptance.**
  - `user_main_fixed` and `user_main_dollar` become `kind: run` conformance
    tests. Their `.stdout` has `System`'s 9 field names (args, alloc, stdin,
    stdout, stderr, fs, clock, process, random), on the interpreter, cgen and
    native.
  - Only the changed outputs listed below. The M3 tests pass, and the
    assertions never fire.
  - std's source is unchanged except its comments.
  - Derive and lint timing is within 10% of today; otherwise stop and ask.
  - The `bootstrap-update` is committed.
- **Changed outputs allowed:**
  - `crash_min`: it runs (exit 0);
  - `12-generics/fn_type_param_main`: kind `run`;
  - `13-comptime/ct_only_main_call`, `ct_only_test`, `ct_only_inferred`:
    rewritten as loops with `field_info(t, i)`, giving E0485 with the chain;
  - `13-comptime/ct_only_type_position`: adds a late `zero(u)`, E0486 naming
    the use;
  - `13-comptime/ct_only_unknown_type`, `05-types/opt_type`,
    `type_no_runtime`, `expr_type_at_runtime`, `type_runtime_var_written`,
    `type_runtime_field`, `13-comptime/type_info_runtime`: the uses move into
    a `test` block, with E0485 at the same constructs;
  - `13-comptime/registry_key`: line 9 is valid, and a late `h(u)` is added
    (E0486);
  - `13-comptime/type_info_index_not_known`: `test "x" { _ = name(0) }`,
    giving E0485 at the call;
  - the 10 headers that name retired ids.
- **Unchanged, and to be confirmed:**
  - `ct_only_main`, `ct_only_materialise`, `ct_only_field_loop`,
    `ct_only_opt_type`, `ct_only_type_param`;
  - `fn_variadic_any_type_value`.
- **Tests (about 30):**
  - one per static-use position (15);
  - `scan_ident`, `skipped_block`, `status_cycle`, `literal_capture`,
    `const_hint`, `tag_late`;
  - `tyfn_late` (E0486, R1) and `tyfn_late_value`;
  - `local_fn_dollar`, `member_sel`;
  - a shared body as a value, an alias, a typed-constant value;
  - a D10 late call, a module-scope `#run` that reaches a late call, `..any`;
  - a partial instantiation whose clause over a non-shared parameter fails.
- **Docs:**
  - `docs/spec.md` (the rest of §3, and the grep);
  - the tutorial's compile-time chapter, rewritten around §1's rule;
  - `compiler/README.md` (the scan, and the comptime-required-position
    checklist);
  - `docs/tech-debt.md` (the scan and checker duplication);
  - the header of `std/meta/meta.w`, and 15 comments;
  - `docs/std`;
  - `design.md` (a decision that supersedes 73(1)).

### 5.6 M4: drop `$` on `type` parameters (≈ 0)

- **Scope.**
  - Remove `$` from `type` parameters in std (30 occurrences), the tutorial
    (6), the compiler (2) and the spec (28), after M3's `bootstrap/w1.c` is
    committed.
  - `std/STYLE.md`, and `docs/std`.
- **Acceptance.**
  - No `$X: type` is left in std, the tutorial, the compiler or the spec.
    Conformance tests keep some, to cover D3's optional `$`.
  - `std-docs-fresh` and `boot-fixpoint` pass. Green.
- **Changed outputs allowed:** `docs/std` only.
- **Docs:** delete this file, and update `docs/roadmap.md`.

## 6. The M2a stop point

**Stop and ask the user** if either of these happens:

- a false positive remains that no rule adjustment removes;
- a timing target is missed: under 5% of check time for w1, or under 15% for a
  small program.

The user then decides D6: keep the definition check, restrict it, or drop it
(AS then needs only the sharing scan). Rewriting std or tests to hide a false
positive is **forbidden**.

**The M2a classification.** It is applied in this order, and the first match
wins. The report line prints the reported node's pending set, and the
expected type's pending set.

1. **w1 bug.** The report concerns an unknown type: its message, or its
   expected or actual type, names an unknown type, or the node's expected type
   is pending. This violates `generic.def.pending`, so w1 is fixed within M2a.
   It does not count towards stop-and-ask.
2. **Latent.** The reported node's pending set, and its expected type's
   pending set, are empty, and no enclosing `if` or `switch` is a pending
   selection (a trap or a violated clause under one has an empty pending
   set, yet a binding that does not select it avoids it: it falls to step
   3, or to step 4).
3. **Latent, with a witness.** The error holds for every binding of the
   pending names: no binding makes the reported code valid. A concrete
   instantiation that reproduces the same code at the same place with
   M2a's compiler is the witness. It is written as a test, kept for M2b,
   and its path goes into the tally. A report that some binding avoids
   (the end of a body that one static branch reaches, say) is not latent,
   even with a witness: it falls to step 4.
4. **False positive.** Everything else. Only these lead to a rule adjustment,
   or to stop-and-ask. If no witness is found, the report falls here, which
   errs on the safe side.

Record the procedure, the counts, the timing and the witness paths in
`docs/tech-debt.md`.

## 7. Regressions and weakenings

### 7.1 Deliberate regressions

**Deliberate regressions** (these programs work today and fail after the
change):

- **R1.** A `fn(t: type) -> type` helper that builds a nominal type, called
  with a computed type, is E0486 (`tyfn_late`).
- **R2.** A plain `t: type` helper that certainly traps for a constant type is
  a compile error wherever ordinary code, or a constant-argument call in
  generic code, reaches it statically. This holds even under a run-time guard
  (`r2_contra`). It matches the same fold written inline.
- **R3.** `t: type` recursion over distinct types is bounded by
  `limit.inst.depth`.
- **R4.** A new, narrow E0907: a sharing verdict needed through a macro
  expansion that is in progress.
- **R5.** D15. There is no case in std.

### 7.2 Weakened and relaxed

**Weakened, as one class** (errors today that become run-time traps): every
trap that depends on a compile-time parameter of `$` code, and does not reach
ordinary code through calls that must execute. That means a trap in a run-time
branch, a loop body, a `defer`, an `else` block, an audit or a nested literal
of an instantiation, or one reached only through such a call
(`fold_guard_dollar`, `helper_guard_dollar`, `nested_lit`).

**Relaxed (M1):** statically unreachable code of non-generic bodies is still
checked, but its trapping folds, trapping evaluations and violated clauses are
no longer reported (`dead_fold`; `if false { _ = sum(a[..]) }` with `f64`, which
is E0607 today). No conformance file depends on the old behaviour.

### 7.3 Counts (retake at each milestone start)

- std: 30 `$X: type`, and 14 `t: type` (meta 6, derive 2, lint 1,
  `ast.decl_of`, 4 `*_tag` readers).
- Tutorial 6, compiler 2, spec 28.
- 10 conformance headers name retired ids:
  - `12-generics/fn_type_param_main`, `fn_type_param_not_comptime`;
  - `13-comptime/ct_only_field_loop`, `ct_only_inferred`, `ct_only_locals`,
    `ct_only_opt_type`, `ct_only_type_param`, `ct_only_type_position`,
    `ct_only_type_result`, `ct_only_unknown_type`.

## 8. Left to implementation

These items fix no rule. Each belongs to the milestone named, and each is
checked by that milestone's tests.

| # | Item | M |
|---|---|---|
| I1 | Check the expansions of std macros for other conditionally evaluated operands (for example the `@prof.count` amount when instrumentation is off). If one is not a static `if`, treat it as an excluded operand | M1 |
| I2 | Store trap-statement marks in the instance's annotation set (the statement node's `a_val`), read by the lowerer through `inst_enter`. A retry refills them | M1 |
| I3 | Mark lowering sites: <ul><li>the top of `if_stmt`, passing the node id (it covers both `else if` recursions, `lstmt.w:417` and `:431`);</li><li>the `.labeled` case or `loop` (`lstmt.w:106`);</li><li>`&&`/`||` in `cond` (`lexpr.w:893`) and in value lowering;</li><li>the messages of `assert_stmt` (`lstmt.w:770`);</li><li>the detail operand of `return`</li></ul> | M1 |
| I4 | Left places of a trap statement (`a[i] = …`, `op_assign` targets, `&` operands, receivers taken by address) are lowered with `place()`, which defers their checks, and then dropped | M1 |
| I5 | Rollback: tag seeds and edges with their owning instance, and on a retry remove only that instance's records | M1 |
| I6 | `run_typefn` and the signature path call `ct_call` with `clause = false`, which reports E0901 directly. They capture the trap into the `Inst`, with the §3.8 fields, and let the caller decide | M1 |
| I7 | `backend.site_text` applies the name override (+2 lines); `ir.Site` gains a `Span`; document both in `docs/ir.md` | M1 |
| I8 | Interpreter `raise` (`interp/trap.w:103–104`): take the frame caller only for sites without `has_fmt`, and honour the override. No current output changes, because no `requires_` site has `has_fmt` today | M1 |
| I9 | `dep_scan`: decide the dependence of instance parameters and results by name against `iargs`; use `a_sym` for body locals, and the symbol's own file annotations inside expansions | M1 |
| I10 | The unfolded-trap mark is consulted by `ct_value`, by the static `if`/`switch` operands and by the E0486 sites, which turn the statement into a trap statement instead of reporting E0486 | M1 |
| I11 | Align the message of computed queries (`interp/ctinfo.w:59`) with `trap.report.query` | M1 |
| I12 | Count reads for E0502 by a name scan of skipped statements and operands against the in-scope `Error` variables | M1 |
| I13 | Dump the type-id table of w1, std's tests and `any_ids*` before and after M1, and list any shift | M1 |
| I14 | The run-time trap and report cases go in two `kind: test` files, adding 2 lines to `compiler/tests/c_smoke.txt` | M1 |
| I15 | The side-effect channels of the pseudo-instance (`edges`, `ctuses`, `preqs`, `matuses`, `ccalls`, queued instances, `note_use`/`prog`, `number_types`): discarded in M2a; in M2b, kept, with the pseudo-instance an `Inst` that `program_insts` treats as the program's | M2a, M2b |
| I16 | The aggregation script for the M2a corpus run (outside `compiler/`, +20) | M2a |
| I17 | `assert_not_shared(c, n)` at the 7 comptime-required sites not marked by `ct_ctx`, plus one check in ident resolution under `ct_ctx` | M3 |
| I18 | Recount at each milestone start. At fac0e1d, std has 27 lines with `$X: type` (30 occurrences), the compiler 2 (`vec.w:13`, `:63`), and the spec 28 | all |


## 9. Open points

1. M2a decides D6 (§6). This can only be measured.
2. `ct.must.exec` treats every loop body as conditional, so a certain trap in
   `for i in 0..3` of generic code is deferred. This errs in the safe
   direction, and it can be refined later.
