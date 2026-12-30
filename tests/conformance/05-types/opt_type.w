// rules: ct.only.opt type.type.no_runtime
// kind: compile-error
// flags: --lib
// ?type is compile-time-only: permitted in compile-time positions and
// compile-time-only functions, not in other run-time code.
T :: ?type
first :: fn(t: type) -> ?type { return type_info(t).pointer }
f :: fn() { x : ?type = none }
