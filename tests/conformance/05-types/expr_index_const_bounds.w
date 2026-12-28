// rules: type.array.index_ct
// kind: compile-error
// flags: --lib
A :: [4]int.{1, 2, 3, 4}
B :: A[4]
