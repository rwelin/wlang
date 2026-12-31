# Tour of W

A guided tour of the language as one self-contained HTML page (no external
resources). Every runnable example is run when the page is generated and its
real output, diagnostics and exit status are embedded, so the page cannot
drift from what the compiler does.

    make tour            # writes build/tour/index.html (builds build/bin/w1 first)
    W1=compiler/build/w1 python3 docs/tour/gen.py   # with another w1

- `gen.py`: runner and syntax highlighter; copies `examples/` to
  `build/tour/work` and runs them there with the repository's std.
- `content.py`: the sections (prose, examples, commands to run).
- `template.html`: page layout and styles.
- `examples/`: the example programs.

Update the tour whenever a user-visible feature lands. It is an informative
introduction; the normative reference is `docs/spec.md`, and the standard
library's reference is `docs/std/` (generated from std's doc comments). To
learn W step by step, by building programs, read the
[tutorial](../tutorial/README.md).
