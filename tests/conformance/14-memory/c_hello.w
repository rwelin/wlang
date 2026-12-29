// rules: ctarget.c89 mem.target.c_requirements build.driver.commands build.driver.target_default
// kind: c-run
// args: one two
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "hello % %\n", len(sys.args), sys.args[2])
    return 7
}
