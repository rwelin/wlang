// rules: macro.loc.direct macro.loc.rule trap.loc.generated
// kind: trap
// A construct of an argument keeps its own (direct) location.
twice :: fn(e: code) -> code { return #quote($(e) + $(e)) }
main :: fn(sys: *System) -> int {
    xs := [2]int.{ 1, 2 }
    i := 2
    return @twice(1 +
        xs[i])
}
