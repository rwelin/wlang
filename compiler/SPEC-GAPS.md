# Spec gaps found while writing w1

w1 was written from `docs/spec.md` and the conformance suite alone. Where
they did not determine what w1 had to do, the question was recorded here
and then settled in the spec (or, for G27 and G28, in the informative
`docs/ir.md`), with conformance tests. Every gap is resolved; this is the
index from the gap numbers (used in commit messages and comments) to the
rules that settled them. The full entries — question, assumption,
resolution — are in the git history of this file.

| gap | question | settled by |
|---|---|---|
| G1 | location of E0220 (contracts without a body) | `syn.fn.contract_body`, Appendix C E0220 |
| G2 | the "first" lexical error when one token has several | `lex.literal.order`, `diag.report.lex_token` |
| G3 | a backslash at the end of a line inside a literal | `lex.literal.order` |
| G4 | priority among number-literal errors | `lex.num.order` |
| G5 | `'ab` without a closing quote: E0122 or E0123 | `lex.literal.order` |
| G6 | what counts as a nesting level | `limit.nest.depth`, `limit.nest.syntax` |
| G7 | type context in enum member values | `syn.type_ctx.reset` |
| G8 | `f(),` as an expression statement | `syn.exprlist.trailing` |
| G9 | E0001 at every [later] construct or the first per declaration | `v0.later.syntactic` |
| G10 | [later] constructs only the checker can recognise | `v0.later.checked` |
| G11 | relative order of E0001 and syntax errors | `v0.later.order`, `v0.later.syntactic` |
| G12 | position of an automatic semicolon and of end of file | `diag.loc.syntax`, `lex.semi.position` |
| G13 | display paths of a single-file program | `mod.root.file`, `diag.loc.path` |
| G14 | `--name=value` and `--name value`; usage errors | `build.driver.flag_order`, `build.driver.usage` |
| G15 | default type of mixed untyped constant expressions | `expr.untyped.class`, `expr.untyped.mixed`, `expr.expected.shift` |
| G16 | exactness of untyped float constants | `expr.untyped.float_value`, `lex.float.round` (design.md decision 47) |
| G17 | expected type through unary `-` and `~` | `expr.untyped.def`, `expr.expected.positions`, `expr.untyped.fit` |
| G18 | location of E0485 for a type used as a value | `type.type.no_runtime`, `type.type.mismatch` |
| G19 | `requires audit` clauses and constant-argument checking | `fn.requires.ct_audit` |
| G20 | constant-argument requires clauses that call functions | `fn.requires.const_calls` |
| G21 | exhaustiveness of a `switch` whose operand has an error | `stmt.switch.error_operand` |
| G22 | a project module named `main` | `mod.import.main` |
| G23 | E0309 for a type whose layout is needed while it is defined | `decl.order.cycle_uses` |
| G24 | order of E0904 against argument errors | `expr.call.order` |
| G25 | temporary diagnostics for unimplemented features (w1 only) | not a gap; removed with them |
| G26 | type ids of types that only reach `from_any` / `any_is` | `generic.any.ids` |
| G27 | the representation of `f32` constants in the IR | ir.md §4.1 (each implementation's own) |
| G28 | the frame header pool and the call limit | ir.md §7.1, `limit.rt.frames`, `trap.msg.impl_defined` |
| G29 | interpreter-only trap kinds | `trap.kinds.only`, `build.driver.run_foreign`, `trap.kinds.ub` |
| G30 | canonical form of compile-time arguments | `type.name.ct_value` |
| G31 | what `limit.ct.steps` counts | `limit.ct.step_count` |
| G32 | the name of a type-function result the instantiation did not create | `generic.typefn.created`, `type.name.canonical`, `generic.infer.order` |
| G33 | E0903 (`limit.ct.heap`) is not reachable in v0 | `limit.ct.heap_what` |
| G34 | unit and location of E0907 for a symbol cycle through an evaluation | `ct.cycle`, `ct.cycle.report` |
| — | operator and operand errors in one unit | `expr.op.order` |
| G35 | `w build` when the compiler cannot run a C compiler | `build.driver.target_default` |
| G36 | `min`/`max` of floats with NaN or signed zeros | `builtin.minmax.float` |
| G37 | correct rounding of `f32` text on a C89-only host | `trap.format.float.exact` |
| G38 | expected type for untyped arguments of `min`, `max`, `abs` | `builtin.minmax.expected` |

Five behaviours of stage0 that looked like bugs while writing w1 are
correct; the rules now say so explicitly: `panic` needs a string-literal
format (`builtin.panic.format`, `assert.format.literal`); named constants
are `int` unless given a type (`decl.const.inferred`); keywords cannot be
enum member names (`lex.ident.keyword`); one import cannot appear in two
files of a module (`mod.import.decl`, `decl.unique.module`); `std/list`
works with any element type (`std.list.any_type`).
