// rules: build.driver.usage
// kind: compile-error
// flags: --release=1
// stderr: ignore
main :: fn(sys: *System) -> int { return 0 }
