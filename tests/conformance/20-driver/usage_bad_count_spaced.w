// rules: build.driver.usage
// kind: compile-error
// flags: --ct-steps x
// stderr: ignore
main :: fn(sys: *System) -> int { return 0 }
