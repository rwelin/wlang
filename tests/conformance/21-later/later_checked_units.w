// rules: conf.later.report diag.report.per_unit
// kind: compile-error
// A [later] construct that only the checker recognises is an ordinary
// error of its unit: the errors of other units, and the missing main, are
// reported with it.
h :: fn(s: string) { switch s { case "a": } }
k :: fn() -> int { return undefined_name }
