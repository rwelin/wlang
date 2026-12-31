// rules: build.driver.usage build.driver.flags
// kind: compile-error
// flags: --lint=maybe
// stderr: ignore
main :: fn(sys: *System) -> int { return 0 }
