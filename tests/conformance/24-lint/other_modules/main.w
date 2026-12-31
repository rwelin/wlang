// A lint follows callees into other modules (lint.callee, lint.module_of,
// lint.is_pure); main is linted, rules is not.
rules :: import "rules"
util  :: import "util"

#lint rules.calls

total :: fn(xs: []int) -> int {
    n := 0
    for x in xs { n += util.twice(x) }
    return n + util.count(xs)
}
