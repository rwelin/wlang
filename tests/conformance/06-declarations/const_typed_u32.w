// rules: decl.const.inferred decl.const.typed
// kind: check
// flags: --lib
X : u32 : 5
Y :: X + 1
f :: fn() -> u32 { return Y }
