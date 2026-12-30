// rules: v0.later.report diag.report.per_unit
// kind: compile-error
// A [later] construct that only the checker recognises is an ordinary
// error of its unit: the errors of other units, and the missing main, are
// reported with it.
h :: fn() -> int { return type_info(int) }
k :: fn() -> int { return undefined_name }
