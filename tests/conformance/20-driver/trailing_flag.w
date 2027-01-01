// rules: build.driver.trailing build.driver.flag_order
// kind: compile-error
// args: --lib
// stderr: ignore
// a flag after <prog> is not a flag of w check: a usage error, even one the
// program would need (it has no main)
x :: 1
