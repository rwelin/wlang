// rules: std.macro.flags macro.fail.report
// kind: compile-error
// flags: --lib
flags :: import "std/flags"
@flags.derive(int, Ints, int_bit)
