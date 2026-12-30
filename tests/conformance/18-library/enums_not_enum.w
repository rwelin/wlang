// rules: std.macro.enums macro.fail.report
// kind: compile-error
// flags: --lib
enums :: import "std/enums"
Point :: struct { x: int }
@enums.to_string(Point, point_name)
