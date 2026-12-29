// rules: build.driver.usage
// kind: compile-error
// flags: --audit=maybe
// stderr: ignore
main :: fn(sys: *System) -> int { return 0 }
