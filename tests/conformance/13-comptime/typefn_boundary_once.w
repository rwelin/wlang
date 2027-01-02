// rules: ct.trap.fail trap.report.eval
// kind: compile-error
// cmd: run
// A boundary call in a type function's body is evaluated: its report is
// the evaluation's, once.
helper :: fn($T: type) -> int { return field_info(T, 0).offset }
Box :: fn($T: type) -> type { _ = helper(int); return struct { v: T } }
main :: fn(sys: *System) -> int { b: Box(u8); return 0 }
