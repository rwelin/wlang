// rules: build.driver.flag_command build.driver.usage
// kind: compile-error
// flags: --target=c
// stderr: ignore
// --target belongs to w build; w check rejects it
main :: fn(sys: *System) -> int { return 0 }
