// rules: std.macro.flags
// kind: run
fmt :: import "std/fmt"
flags :: import "std/flags"
Perm :: enum { read; write; exec }
@flags.derive(Perm, Perms, perm_bit)
Many :: enum { m0; m1; m2; m3; m4; m5; m6; m7; m8; m9; m10; m11; m12; m13; m14; m15; m16 }
@flags.derive(Many, Manys, many_bit)
main :: fn(sys: *System) -> int {
    rw := cast(u8, perm_bit(.read)) | cast(u8, perm_bit(.write))
    _ = fmt.print(sys.stdout, "% % % % %\n", size_of(Perms), rw, cast(u8, perm_bit(.exec)), size_of(Manys), cast(u32, many_bit(.m16)))
    return 0
}
