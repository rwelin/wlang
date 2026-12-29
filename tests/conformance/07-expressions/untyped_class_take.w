// rules: expr.untyped.class expr.untyped.default expr.assignable
// kind: compile-error
// flags: --lib
// an INT-class expression containing a CHAR cannot take a float type:
// it takes its default type int, which is not assignable to f64
X : f64 : 'a' + 1
