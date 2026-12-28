// rules: decl.order.cycle
// kind: compile-error
// flags: --lib
T :: [len(x)]int
x :: T.{}
