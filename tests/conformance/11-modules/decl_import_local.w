// rules: mod.import.where
// kind: compile-error
// flags: --lib
f :: fn() {
    io :: import "std/io"
}
