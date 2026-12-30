// The examples of std/flags, shown in its reference (std/STYLE.md §11).
flags :: import "std/flags"

Perm :: enum { read; write; exec }
@flags.derive(Perm, Perms, perm_bit)

has :: fn(s: Perms, p: Perm) -> bool { return cast(u8, s) & cast(u8, perm_bit(p)) != 0 }

test "example: flags.derive" {
    rw := cast(Perms, cast(u8, perm_bit(.read)) | cast(u8, perm_bit(.write)))
    assert(has(rw, .write) && !has(rw, .exec))
    assert(size_of(Perms) == 1)
}
