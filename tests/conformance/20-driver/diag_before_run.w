// rules: build.driver.stdout build.driver.commands conf.impl.driver
// kind: compile-error
// cmd: run
// a compile error: w run reports it and exits 1 without running main
io :: import "std/io"
main :: fn(sys: *System) -> int {
    _ = io.write_str(sys.stdout, "never printed\n")
    return undefined_name
}
