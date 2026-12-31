// rules: macro.call.callee
// kind: run
// A module-scope constant whose value is a module-scope function is the
// macro that function is.
id :: fn(e: code) -> code { return e }
alias :: id
main :: fn(sys: *System) -> int { return @alias(3) - 3 }
