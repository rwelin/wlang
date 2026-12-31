# Notes for the orchestrator

Found while writing the tutorial. Nothing here was changed; these are
for whoever owns the spec, the compiler or std.

## Spec and implementation mismatches

1. **Code-as-data syntax is still tagged [later] outside §24.** §24 is
   [v0] and w1 implements macros, quotes, tags, `#insert` and lints
   (M2–M4), but:
   - §2.6 `lex.directive.known` lists `#insert`, `#quote` and `#tag` as
     [later];
   - §3.1 and §3.3 tag `MacroCall`, `TagItem`, `#insert`, `Quote` and
     `Unquote` as [later], and so do `Name`, `Str` and `SwitchStmt`'s
     unquote, and the §3.2 statement-shape table (`ExprList Block`,
     "[later] an `#insert`, a macro invocation …");
   - §0.4 says "[later] Each module-scope macro invocation and each
     declaration it generates is a unit too".
2. **`bytes` is [later] in spec §5.22, but w1 implements it**
   (`cast(bytes, "hi")` runs; the tour says "implemented in w1 only").
   Either the heading should be [v0], or the tour should say w1 runs
   ahead of the spec here. The tutorial mentions `bytes` in one
   sentence (chapter 5) and does not depend on it.

## Usability observations (not bugs)

3. **A trap inside std has no user call site.** In chapter 14, a use
   after free in user code (a freed string passed to `map.put`) was
   reported only as

   ```
   trap: stale: reference expects generation 1, heap header has generation 2
     at std/map/map.w:61:28 in std/map.hash_string
   ```

   with no line in the user's code. `requires` traps have `called
   from`; other kinds have nothing. The leak report already uses "the
   innermost call site outside std"; a `called from` line with the
   innermost non-std call site for every trap in std would have pointed
   at the bug directly. (Error-return traces, spec §10.4, are a
   different thing.) The chapter shows the report as it is.
4. **`fmt.print` prints an enum value as `<main.Suit>`**, not as its
   member name (`fmt` formats types it does not know as the type name,
   as specified). Printing an enum is common enough that a beginner
   will hit this in the first hour; chapter 12 works around it with
   `@enums.to_string`. A `fmt` rule for enums (member name via
   `type_info`) might be worth considering.
5. The E0602 message names `#count` ("a contract, assert or #count
   value can only call pure functions"); it shows up in chapter 3's
   transcript `03-functions/impure.out` and will change with M7. Run
   `sh docs/tutorial/check.sh --update` after M7 lands.

## To update after M7

6. Chapter 13's instrumentation section is marked
   `<!-- update after M7 -->`: rewrite it with `@prof.zone` /
   `@prof.count` and add a checked example
   (`w1 run --instrument=zones --profile-summary=- …`), once `#zone` is
   gone. Until then it has no checked example, on purpose, so that the
   removal of `#zone` doesn't break `make tutorial-check`.
