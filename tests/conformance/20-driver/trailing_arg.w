// rules: build.driver.trailing build.driver.usage
// kind: compile-error
// args: extra
// stderr: ignore
// w check takes nothing after <prog>
main :: fn(sys: *System) -> int { return 0 }
