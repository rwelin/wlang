// rules: lex.directive.known
// kind: compile-error
// flags: --lib
// #zone and #count are no longer directives (std/prof replaces them).
f :: fn() {
    #zone "z" {}
}
