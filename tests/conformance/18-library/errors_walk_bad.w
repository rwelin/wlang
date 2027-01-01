// rules: std.errors.walk
// kind: compile-error
// flags: --lib
// A detail type with two causes in one level (also through an array of
// two), or a cause in a field that is not pub, cannot be walked: E0921
// at the macro invocation of the walking function in std/errors, in each
// instantiation (one diagnostic per location).
errors :: import "std/errors"
Two    :: struct { pub a: errors.Cause(int); pub b: ?errors.Cause(int) }
Arr    :: struct { pub a: [2]errors.Cause(int) }
Hidden :: struct { c: errors.Cause(int) }
One    :: union { a: errors.Cause(int); b: errors.Cause(bool) }     // one variant at a time: fine
f1 :: fn() -> int { return errors.depth(Two.{}) }
f2 :: fn() -> bool { return errors.find(Arr.{}, int) != none }
f3 :: fn() -> int { return errors.depth(One.a(.{})) }
f4 :: fn() -> bool { return errors.is(ok, Hidden.{}, X) }
X :: error "x"
