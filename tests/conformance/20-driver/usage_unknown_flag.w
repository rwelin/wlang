// rules: build.driver.usage
// kind: compile-error
// flags: --no-such-flag
// stderr: ignore
main :: fn(sys: *System) -> int { return 0 }
