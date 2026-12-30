// rules: macro.loc.rule trap.loc.generated trap.report.condition
// kind: trap
// A trap in code written by a quote is located at the invocation; the
// condition is the canonical text of the quoted condition.
positive :: fn(e: code) -> code { return #quote { assert(($(e)) > 0, "not positive") } }
main :: fn(sys: *System) -> int {
    x := -1
    @positive(x  *  2)
    return 0
}
