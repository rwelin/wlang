# Notes for the orchestrator

Found while writing the tutorial. Nothing here was changed; these are
for whoever owns the spec, the compiler or std.

## Usability observations (not bugs)

1. **A trap inside std has no user call site.** In chapter 15, a use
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
2. **`fmt.print` prints an enum value as `<main.Suit>`**, not as its
   member name (`fmt` formats types it does not know as the type name,
   as specified). Printing an enum is common enough that a beginner
   will hit this in the first hour; chapter 13 works around it with
   `@enums.to_string`. A `fmt` rule for enums (member name via
   `type_info`) might be worth considering.
