// rules: build.mode.checks build.mode.same_behaviour
// kind: trap
// flags: --release
// implicit checks stay on in release mode
main :: fn(sys: *System) -> int {
    x := 9223372036854775807
    return x + 1
}
