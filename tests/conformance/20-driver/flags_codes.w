// rules: build.driver.flag_order diag.format.codes diag.report.status
// kind: compile-error
// cmd: run
// flags: --audit=off --ct-steps 1000
// --name value and --name=value (build.driver.flag_order); codes format
main :: fn(sys: *System) -> int { return "x" }
