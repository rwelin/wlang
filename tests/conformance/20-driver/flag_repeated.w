// rules: build.driver.flag_once build.driver.usage
// kind: compile-error
// flags: --audit=on --audit=on
// stderr: ignore
// a flag given twice is a usage error, even with the same value
main :: fn(sys: *System) -> int { return 0 }
