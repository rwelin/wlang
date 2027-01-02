// rules: generic.def.rtdep generic.def.check
// kind: compile-error
// A constant pending on t whose initialiser reads the loop variable i has
// run-time dependence: no binding of t makes it comptime-known, so the
// definition check reports E0486 (and names_len(S) is not checked).
names_len :: fn($t: type) -> int {
    k := 0
    if n := type_info(t).record {
        for i in 0..n {
            NAME :: field_info(t, i).name
            k += len(NAME)
        }
    }
    return k
}
S :: struct { ab: int; c: int }
N :: names_len(S)
main :: fn(sys: *System) -> int { return N - 3 }
