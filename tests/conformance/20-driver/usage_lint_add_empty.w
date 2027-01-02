// rules: build.driver.usage build.driver.flags lint.add
// kind: compile-error
// flags: --lint-add=
// stderr: ignore
// An empty --lint-add is a usage error (status 2).
main :: fn(sys: *System) -> int { return 0 }
