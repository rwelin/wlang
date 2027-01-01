// rules: conf.later.report conf.impl.later
// kind: compile-error
// cmd: check
// flags: --profile-compiler=trace.json
// An unsupported flag is E0001 before the program is read: the
// program's own error is not reported.
main :: fn(sys: *System) -> int { return "x" }
