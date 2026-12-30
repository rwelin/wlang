// rules: v0.later.report
// kind: compile-error
// flags: --lib
// A module-scope macro invocation; the name it would declare is not
// reported as undefined.
Color :: enum { red; green; blue }
@enums.to_string(Color, color_name)
test "names" {
    assert(color_name(.green) == "green")
}
