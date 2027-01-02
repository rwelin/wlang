// Copied into std/rt by rt_tags.out (E0427): Writer.write is a member, of
// another type.
#tag implements("Writer.write")
pub rt_wrong_type :: fn() -> Error { return ok }
