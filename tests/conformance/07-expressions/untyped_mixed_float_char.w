// rules: expr.untyped.mixed expr.untyped.class
// kind: compile-error
// flags: --lib
// a FLOAT-class expression containing a CHAR can take no type: E0445 at
// the first token of the untyped literal expression
X : f64 : 1.0 + 'a'
Y :: 2 * (2.0 * ('a' + 1))
