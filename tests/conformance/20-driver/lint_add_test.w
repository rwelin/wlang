// rules: build.driver.flags lint.add lint.no_effect diag.lint.status
// kind: compile-error
// cmd: test
// flags: --lint-add=lint.deny(lint.switch_else)
// --lint-add applies to `w test` too; with deny its reports are errors,
// so no test runs.
fmt :: import "std/fmt"
Color :: enum { red; green }
test "colour" {
    c := Color.green
    switch c {
    case .red: assert(false)
    else:
    }
}
