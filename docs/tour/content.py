# Content of the tour. Executed by gen.py (helpers: section, ex, snip, LATER, V0, NOT_RUN).

section("what", "What W is",
"""<p>W is a small systems programming language with manual memory management. Safe code has
<strong>no undefined behaviour</strong>: every reference is checked for bounds and liveness, integer
overflow traps, and contract violations trap with a precise report. Errors are plain values.
All I/O and allocation go through <em>capabilities</em> that the program passes around
explicitly. Contracts and tests are part of the language, and any function can run at compile time.</p>
<p>The goals, from <code>docs/design.md</code> §1:</p>
<table>
<tr><th>Goal</th><th>What it means</th><th>Status today</th></tr>
<tr><td>Batteries included</td><td>The standard library ships as source with the compiler and is meant to cover what most programs need, UI included.</td><td>The v0 core is done: <code>core mem str io fs fmt time proc diag raw c pool list map</code>. JSON, HTTP, PNG, fonts, UI and the rest are """ + LATER + """.</td></tr>
<tr><td>Compile-time execution of anything</td><td>Types are values, and any function can run in the compiler with the full language: loops, allocation, generics, even <code>unsafe</code>.</td><td>""" + V0 + """ <code>#run</code>, constants, type functions, macros and <code>#insert</code> (see <a href="#macros">Macros</a>). The sandboxed compile-time <code>System</code> is """ + LATER + """.</td></tr>
<tr><td>Own backends, no LLVM, no system linker</td><td>The compiler writes executables directly (aarch64 first, then x86-64).</td><td>""" + V0 + """ linux-aarch64 (own encoder and ELF writer, see <a href="#native">the native target</a>), besides the interpreter and the strict-C89 backend. x86-64 is """ + LATER + """.</td></tr>
<tr><td>Data-parallel threading</td><td>Structured fork-join <code>parallel for</code> loops and task blocks, with determinism and data-race freedom checked by the compiler.</td><td>Specified (§15), """ + LATER + """.</td></tr>
<tr><td>Immediate-mode UI</td><td>A zero-dependency UI library with a software rasteriser that speaks the Wayland protocol directly.</td><td>Designed, """ + LATER + """.</td></tr>
<tr><td>Self-hosted, strict C89 bootstrap</td><td>The compiler is written in W, and a generated C89 copy of it is committed.</td><td>""" + V0 + """ <code>bootstrap/w1.c</code> builds with <code>cc -std=c89</code>.</td></tr>
<tr><td>A very fast compiler</td><td>Compile speed constrains the language design itself: an LL(1) grammar, no overloading, local inference, cached instantiations.</td><td>w1 type-checks its own 32k lines in about 0.1 s on a Raspberry Pi 5 (see <a href="#toolchain">the toolchain section</a>).</td></tr>
</table>
<p>Some smaller design rules come up throughout the tour: <em>no methods</em> (all behaviour is free
functions in modules), <em>no null</em>, <em>no module-level variables</em>, <em>no exceptions</em>,
<em>no implicit conversions</em>, <em>no garbage collector</em>, and "when in doubt, leave it out".</p>
<p class="callout">The spec tags each feature <strong>[v0]</strong> (the subset every implementation has, which w1 implements)
or <strong>[later]</strong> (specified but not built yet). This tour marks [later] features with """ + LATER + """
and shows no output for them, except the compiler's real "not supported yet" diagnostic.</p>
""")

section("hello", "Hello, world and capabilities",
"""<p>A program is a directory of <code>.w</code> files, or a single file. Its entry point always has
this signature:</p>""",
snip("main :: fn(sys: *System) -> int", None, "spec §18.1"),
"""<p>There is no global <code>stdout</code>, no ambient heap and no <code>open()</code> you can call from
anywhere. The runtime builds one <code>System</code>, a struct of capabilities, and passes it to
<code>main</code>. Whatever a function needs, it receives as a parameter.</p>""",
ex("hello.w", [("w1", ["run", "hello.w"])]),
"""<p>Even this small program shows a few W habits:</p>
<ul>
<li><code>name :: value</code> declares a constant. Functions, types, modules and errors are all constants.</li>
<li><code>io.write_str</code> returns an <code>Error</code>, and you can't silently ignore it (see <a href="#errors">Errors</a>).</li>
<li>Semicolons are inserted automatically at line ends, as in Go.</li>
</ul>
<p>The <code>System</code> as defined in <code>std/core</code> (the capabilities marked """ + LATER + """ are not available yet):</p>""",
snip("""pub System :: struct {
    pub args:    []string       // program arguments; args[0] is the program path
    pub alloc:   *Allocator     // general-purpose heap
    pub stdin:   *Reader
    pub stdout:  *Writer
    pub stderr:  *Writer
    pub fs:      *Fs
    pub clock:   *Clock
    pub process: *Process
    pub random:  *Random        // [later]
    pub threads: *ThreadPool    // [later]
    pub net:     *Net           // [later]
    pub ui:      *UiPlatform    // [later]
}""", "std/core", "spec §18.2"),
"""<p>Pass on only what a callee needs. A function that takes a <code>*io.Writer</code> can write to it,
and that's all it can do: it has no access to files, the heap or the clock.</p>""",
ex("caps.w", [("w1", ["run", "caps.w", "Ada"], {"SHELL": "/bin/bash"})]),
"""<p>A capability is an ordinary struct of a <code>data: any</code> and some function values, so a test can
build its own. This one captures output in a string builder:</p>""",
ex("fakewriter.w", [("w1", ["test", "fakewriter.w"])]),
)

section("decls", "Declarations, constants and basic types",
"""<p>Every declaration is built from <code>:</code>.</p>
<table>
<tr><th>Form</th><th>Meaning</th></tr>
<tr><td><code>X :: e</code></td><td>constant, type inferred (module or block scope)</td></tr>
<tr><td><code>X : T : e</code></td><td>constant of type <code>T</code></td></tr>
<tr><td><code>x := e</code></td><td>variable, type inferred (block scope only)</td></tr>
<tr><td><code>x : T = e</code></td><td>variable of type <code>T</code></td></tr>
<tr><td><code>x : T</code></td><td>variable set to the zero value of <code>T</code> (<code>T</code> must have one)</td></tr>
</table>
<p>There are no module-level variables at all, so all mutable state lives in locals or in memory reached
through parameters. Constant initialisers are evaluated at compile time.</p>""",
ex("decls.w", [("w1", ["run", "decls.w"])]),
"""<h3>Basic types</h3>
<p><code>bool</code>, <code>i8 i16 i32 i64 u8 u16 u32 u64</code> (<code>int</code> = <code>i64</code>, <code>uint</code> = <code>u64</code>),
<code>f32 f64</code>, <code>rune</code> (always a Unicode scalar value), <code>string</code> (an immutable, always-valid UTF-8 view),
<code>Error</code>, <code>rawptr</code> (for unsafe code), <code>any</code> and <code>type</code> (compile time only).
Every target is 64-bit, little-endian and LP64.</p>
<h3>Untyped literals, typed constants</h3>
<p>Literals are <em>untyped</em> until context gives them a type, which is why <code>small : u8 = ~0</code> above is 255.
A literal that doesn't fit its type is a compile error:</p>""",
ex("untyped_err.w", [("w1", ["check", "untyped_err.w"])]),
"""<p>Named constants are not untyped, though: <code>N :: 10</code> is an <code>int</code>, and there are no implicit
conversions, so this doesn't compile either. Write <code>N : u32 : 10</code> if you want a <code>u32</code>.</p>""",
ex("untyped_err2.w", [("w1", ["check", "untyped_err2.w"])]),
"""<p>The only implicit conversions are literal typing, <code>T</code> → <code>?T</code>, <code>none</code> → <code>?T</code>,
the return placeholder <code>_</code>, and arguments to a <code>..any</code> parameter. Everything else is spelled
out with <code>cast(T, x)</code> (which traps if the value doesn't fit), <code>truncate</code> or <code>bitcast</code>.</p>
<p>A block-scope name may not shadow another local or parameter of the same function, although it may shadow a module-level or universe name:</p>""",
ex("shadow.w", [("w1", ["check", "shadow.w"])]),
)

section("functions", "Functions, multiple results, variadics",
"""<p>A function is a constant whose value is a function literal. Parameters are immutable and passed by
value. A function can return several results, and a variadic parameter <code>xs: ..T</code> arrives as a
<code>[]T</code>. To pass an existing slice to it, spread it with <code>..s</code>.</p>""",
ex("funcs.w", [("w1", ["run", "funcs.w"])]),
"""<ul>
<li>There's no overloading, no default arguments and no closures. A function literal can't refer to a runtime
local of the function around it, so a function value is always just a code address and never allocates.</li>
<li>Results can be named (<code>-&gt; (q: int, r: int)</code>), but only so that <code>ensures</code> clauses can
refer to them. They are not variables.</li>
<li>A call with two or more results may only appear on the right side of <code>:=</code>/<code>=</code>, as the operand of
<code>return</code>, or as a statement.</li>
<li>Generic functions are covered in <a href="#generics">Generics</a>, and contracts (<code>requires</code>) in <a href="#contracts">Contracts</a>.</li>
</ul>""",
)

section("control", "Control flow",
"""<p><code>if</code>/<code>else</code>, <code>while</code>, <code>for</code>, <code>switch</code> and <code>defer</code>.
Conditions must be <code>bool</code>, because there is no truthiness. There is no <code>++</code>, no ternary operator, and
assignment is a statement, not an expression.</p>""",
ex("control.w", [("w1", ["run", "control.w"])]),
"""<table>
<tr><th>Form</th><th>Iterates</th></tr>
<tr><td><code>for i in a..b</code></td><td>integers <code>a ≤ i &lt; b</code></td></tr>
<tr><td><code>for x in s</code> / <code>for x, i in s</code></td><td>elements of an array or slice (copies), with their index</td></tr>
<tr><td><code>for &amp;x in s</code></td><td><code>x: *T</code> points at each element, so the loop can modify it</td></tr>
<tr><td><code>for c, i in str</code></td><td>the runes of a string, with their byte offsets</td></tr>
<tr><td><code>while c</code> / <code>while v := opt</code></td><td>while a condition holds, or while an optional has a value</td></tr>
</table>
<p><code>defer</code> runs when the enclosing <em>block</em> exits, by any path, with the most recent defer running first.
It is lowered statically onto each exit path, so it costs no allocation. A trap does not run defers.</p>
<p><code>switch</code> has no fallthrough. A switch on an enum, a union or a <code>bool</code> must cover every case or have an
<code>else</code> clause:</p>""",
ex("switch_err.w", [("w1", ["check", "switch_err.w"])]),
)

section("data", "Structs, enums, unions, optionals, arrays, slices, strings",
"""<p>Composite literals are written with <code>.{</code>: <code>Vec2.{ x = 1.0, y = 2.0 }</code>,
<code>[3]int.{ 1, 2, 3 }</code>, or just <code>.{ … }</code> / <code>.member</code> where the expected type is already
known. A tagged union is a <code>union</code>, and you inspect it with an exhaustive <code>switch</code> that binds copies of the payload.</p>""",
ex("types.w", [("w1", ["run", "types.w"])]),
"""<ul>
<li><strong>Arrays</strong> <code>[N]T</code> are values and are copied on assignment. <code>[_]T.{…}</code> takes its length from the literal.</li>
<li><strong>Slices</strong> <code>[]T</code> are 24-byte views: a checked reference plus a length. They have no capacity, so growable arrays live in <code>std/list</code>. Indexing is bounds-checked and generation-checked.</li>
<li><strong>Strings</strong> are immutable views that are always valid UTF-8. <code>s[i]</code> is a byte, and slicing must land on code point boundaries (it traps otherwise). There is no <code>+</code> on strings: use <code>str.Builder</code> or <code>fmt.append</code>.</li>
<li><strong>Structs</strong> have C layout in declaration order. They have no <code>==</code>, and each field is private to its module unless marked <code>pub</code>.</li>
<li><strong>Enums</strong> are closed: <code>cast(Color, 7)</code> traps if 7 is not a member's value.</li>
</ul>
<h3>Optionals and <code>?*T</code></h3>
<p><code>?T</code> holds a <code>T</code> or <code>none</code>. You unwrap it with <code>if v := o</code>, <code>while v := o</code> or
<code>unwrap(o)</code>, which traps on <code>none</code>. For pointers, slices and strings the optional costs no extra space,
because <code>none</code> is stored as an impossible value.</p>""",
ex("optptr.w", [("w1", ["run", "optptr.w"])]),
"""<h3><code>any</code></h3>
<p><code>any</code> is a type-erased <em>reference</em>: a checked pointer plus a type id. <code>to_any(&amp;x)</code> creates one,
<code>from_any(T, a)</code> gets a <code>*T</code> back (trapping on a type mismatch), and a type switch dispatches on the dynamic type.
<code>fmt.print</code> takes its arguments as <code>..any</code>, and a value of a type it doesn't know how to format prints as its type name.</p>""",
ex("anyx.w", [("w1", ["run", "anyx.w"])]),
)

section("no", "No methods, no nil, no const",
"""<p>W leaves out three things on purpose.</p>
<h3>No methods</h3>
<p>All behaviour is free functions in modules: you write <code>list.push(&amp;l, x)</code>, never <code>l.push(x)</code>. Name resolution is
a single lookup, and there are no interfaces or traits. Runtime polymorphism uses structs of function values
(like <code>Writer</code> above), and compile-time polymorphism uses generics.</p>""",
ex("nomethod.w", [("w1", ["check", "nomethod.w"])]),
"""<h3>No nil</h3>
<p>A <code>*T</code> always points at a live <code>T</code>, or at least at memory whose generation is checked on access.
"Maybe absent" is spelled <code>?*T</code>. One consequence is that a type containing a non-optional pointer, an <code>any</code>
or a function value has no zero value, so you can't declare one without initialising it:</p>""",
ex("nonil.w", [("w1", ["check", "nonil.w"])]),
"""<p>This is checked at the declaration, with no flow analysis. Struct literals must give every non-zeroable field,
<code>mem.new</code> takes an initial value, and <code>mem.make</code> requires a zeroable element type.</p>
<h3>No <code>const</code></h3>
<p>W has no <code>const</code> qualifier on types. Mutability is a property of the <em>binding</em>: variables are mutable, while
parameters, loop variables, <code>if</code>/<code>case</code> bindings and constants are not. To change a parameter, copy it
into a local. To let a callee change your data, pass a pointer.</p>""",
ex("noconst.w", [("w1", ["check", "noconst.w"])]),
"""<p>Constants live in read-only static data, so a constant may not contain a pointer, a slice or an <code>any</code>
(strings are the exception). Nothing can ever write through a constant.</p>""",
)

section("memory", "Memory: allocators, checked references, arenas, handles",
"""<p>There is no garbage collector. Memory comes from an <code>*Allocator</code>, which you pass explicitly,
usually <code>sys.alloc</code>. In exchange, safe code can't corrupt memory. Every reference carries a
<em>capability</em>, the location of its allocation header and the generation it expects to find there:</p>""",
snip("""*T        (16 bytes)  { addr: u64, gen: u32, hoff: u32 }      // header = addr - hoff
[]T       (24 bytes)  { addr: u64, gen: u32, hoff: u32, len: u64 }
string    (24 bytes)  same as []u8
any       (24 bytes)  { addr: u64, gen: u32, hoff: u32, tid: u32, pad: u32 }
Header    (16 bytes)  { gen: u32, flags: u32, size: u64 }""", None, "spec §14.2–§14.3"),
ex("layout.w", [("w1", ["run", "layout.w"])]),
"""<p>Every dereference compares the reference's <code>gen</code> with the generation in its header, a sequence designed to take five
instructions on aarch64. Freeing a block increments the generation, so <em>every</em> outstanding reference to the
block, including interior pointers and subslices, goes stale at once. An allocator may never hand memory out again
under the same generation. Safe code also can't forge references: there's no pointer arithmetic, no
integer-to-pointer conversion and no untagged union.</p>
<p class="callout">References stay 16 bytes with the header stored next to the payload. That was decided after
benchmarking 8-byte alternatives (<code>design.md</code> §15, decision 57). For links in large data structures,
<code>std/pool</code> handles are the compact option.</p>
<h3>Use after free is a trap, not undefined behaviour</h3>""",
ex("uaf.w", [("w1", ["run", "uaf.w"])]),
"""<p>The trap report names the kind of trap, the reason, and the exact source position (line 11, column 46 is
<code>n.value</code>). The process exits with status 134, as if aborted. The C target produces the same report, byte for byte:</p>""",
run_block([("w1", ["build", "--target=c", "-o", "uaf.c", "uaf.w"]),
           ("sh", ["cc", "-std=c89", "-O2", "-o", "uaf", "uaf.c", "-lm"]),
           ("exe", ["./uaf"])]),
"""<h3>References to locals</h3>
<p>Taking <code>&amp;x</code> of a local is always allowed, and the reference may even escape. A local whose address is taken is
<em>boxed</em>: it lives in a per-thread frame region whose header generation is bumped when the function returns. So W needs
neither escape analysis nor a borrow checker. A dangling reference to a local is simply a stale reference:</p>""",
ex("escape.w", [("w1", ["run", "escape.w"])]),
"""<h3>Arenas</h3>
<p>An arena hands out blocks from big chunks, all under the chunk's single header. Freeing an individual object
does nothing, and <code>mem.arena_reset</code> bumps each chunk's generation, which invalidates every pointer into the
arena at once:</p>""",
ex("arena.w", [("w1", ["run", "arena.w"])]),
"""<h3>Generational handles: <code>pool.Handle</code></h3>
<p>For graphs, entity systems and long-lived links, <code>std/pool</code> stores values in slots and gives out 8-byte
<code>Handle(T)</code> values (<code>{index, gen}</code>). Handles are plain data: they have a zero value, can't tear, and stay
valid when the pool grows. <code>try_get</code> returns <code>none</code> for a removed object, and <code>get</code> requires a valid handle:</p>""",
ex("handles.w", [("w1", ["run", "handles.w"])]),
"""<h3>Leak checking in tests</h3>
<p>A test that takes <code>sys</code> gets a leak-checking allocator. Anything still allocated when the test returns
fails it, and the report gives the innermost call site outside <code>std</code> that made the allocation:</p>""",
ex("leak.w", [("w1", ["test", "leak.w"])]),
"""<p><code>mem.tracking(parent)</code> gives the same counting (<code>live_blocks</code>, <code>live_bytes</code>) as an allocator you
can wrap around any other. Allocators themselves are ordinary W, written with <code>unsafe</code> and <code>std/raw</code> under
a contract of five invariants (spec §14.8, example §22.7).</p>""",
)

section("errors", "Errors are values",
"""<p>An <code>Error</code> is a 32-bit value, and <code>ok</code> (zero) means no error. You declare errors at module scope with
<code>error "message"</code>, and fallible functions return an <code>Error</code> as their last result. There are no exceptions,
no unwinding and no <code>try</code>.</p>
<p>You can't drop an error silently. Calling a function that returns an <code>Error</code> as a bare statement is a compile error:</p>""",
ex("ignore.w", [("w1", ["check", "ignore.w"])]),
"""<p>So is storing an error in a variable that is never read:</p>""",
ex("unread.w", [("w1", ["check", "unread.w"])]),
"""<p>To discard an error deliberately, write <code>_ = io.write_str(…)</code> or <code>n, _ := f()</code>. You'll see
<code>_ = fmt.print(…)</code> throughout this tour.</p>
<h3>Saying how it failed: error details</h3>
<p>The error code itself is just a number. A function that can say <em>how</em> it failed writes its last result as
<code>Error(D)</code>, where <code>D</code> is its <strong>detail type</strong>, an ordinary struct (or union) of your choosing.
<code>return e, d</code> returns the error together with its detail. The caller decides whether it wants the detail:
bind the usual N results and the detail is not even stored, or bind N+1 and the last one is the detail (zero when the error is
<code>ok</code>, or when the callee didn't give one). A plain <code>Error</code> is the same as <code>Error(NoDetail)</code>.</p>""",
ex("errors.w", [("w1", ["run", "errors.w"])]),
"""<p><code>error_name(e)</code> gives the canonical name (<code>main.BadDigit</code>), and <code>error_message(e)</code> the declared text.
The detail costs nothing on success: the callee stores it only on its error path, through a hidden pointer to the caller's
slot, and only if the caller asked for it. Functions with a plain <code>Error</code> pay nothing at all. In the error path,
<code>return _, Err</code> uses the placeholder <code>_</code> for results that have no meaningful value.</p>
<h3>Guards: the <code>else</code> clause</h3>
<p>Most calls are followed by "if it failed, leave". An <code>else</code> clause on <code>:=</code>, <code>=</code> or a call
statement says that in one line: <code>x := f() else err, d { … }</code> stores the results when the error is <code>ok</code>,
and otherwise runs the block with the error (and, if you name it, the detail) bound. The block must leave with
<code>return</code>, <code>break</code>, <code>continue</code> or <code>panic</code>, so <code>x</code> is always set afterwards,
and <code>err</code> exists only inside it. On an optional, <code>else</code> runs the block on <code>none</code>.
Every exit is still written out at the call: this is a guard, not propagation.</p>""",
ex("guard.w", [("w1", ["run", "guard.w"])]),
"""<h3>Wrapping causes</h3>
<p>The standard library uses details where a failure has context worth keeping: <code>fs</code> functions return
<code>Error(fs.Detail)</code> (the operation, the path, and an OS error number), and <code>str.from_bytes</code> returns the offset of the
first invalid UTF-8 sequence. Each module that has a detail type also has a <code>show</code> function that prints it.
A layer above keeps its callee's detail as a payload of its own detail type, usually a union, and passes the error code up unchanged.
This is spec example §22.12:</p>""",
ex("config.w", [("sh", ["cat", "good.ini", "bad.ini"]),
                ("w1", ["run", "config.w", "good.ini", "missing.ini", "bad.ini"])]),
"""<p>A detail can't be lost by accident. <code>return f(…)</code> forwards <code>f</code>'s detail, and only compiles when the detail
types agree (or one of them is <code>NoDetail</code>):</p>""",
ex("forward.w", [("w1", ["check", "--lib", "forward.w"])]),
"""<p>std's parsers report details the same way. <code>str.parse_int</code> and <code>str.parse_float</code> say <em>where</em>
the text went wrong, and <code>str.show</code> prints it. <code>parse_float</code> gives exactly the value the same
literal has in a program. The <code>fmt</code> format string has no options: wrappers such as <code>fmt.pad</code>,
<code>fmt.fixed</code> (exact, rounded half to even), <code>fmt.hex</code> and <code>fmt.quoted</code> say how a value is
written, and <code>fmt.sprint</code> returns the text as a new string:</p>""",
ex("numbers.w", [("w1", ["run", "numbers.w", "2.5", "1e-3", "0.125", "1,5", "1e400", "7"])]),
"""<p>For tools that report <em>many</em> problems per call (a compiler, a linter), <code>std/diag</code> still has the
<code>diag.Sink</code> capability: <code>diag.writer_sink</code> prints reports as they come, and <code>diag.collector</code> keeps copies.</p>""",
)

section("contracts", "Contracts and asserts",
"""<p>Contracts are part of a function's signature. A <code>requires</code> clause is a precondition, and its failure blames
the <em>caller</em>. An <code>ensures</code> clause is a postcondition, and its failure blames the <em>callee</em>. In an
<code>ensures</code> clause, <code>old(e)</code> is the value of <code>e</code> on entry.</p>""",
ex("contracts.w", [("w1", ["run", "contracts.w"])]),
"""<p>The report quotes the failing clause and, for <code>requires</code>, the call site that broke it. A postcondition failure looks like this:</p>""",
ex("ensures.w", [("w1", ["run", "ensures.w"])]),
"""<h3>assert and audit</h3>
<p><code>assert(c)</code> and <code>assert(c, "fmt %", x)</code> are checked in every build mode. <code>audit(…)</code> is for
expensive checks: it runs in debug and test builds and is skipped in <code>--release</code>, and a skipped audit
is never assumed true by the optimiser.</p>""",
ex("audit.w", [("w1", ["run", "audit.w"]), ("w1", ["run", "--release", "audit.w"])]),
"""<p>A contract or assert (or a counter's amount, below) may only call <em>pure</em> functions. Purity is inferred, never declared: a function is pure if it does no I/O,
doesn't allocate, and writes only its own locals. So a check can never change what the program does:</p>""",
ex("purity.w", [("w1", ["check", "purity.w"])]),
"""<h3>Contracts checked at compile time</h3>
<p>When every parameter a <code>requires</code> clause mentions receives a compile-time-known argument, the compiler evaluates the
clause while compiling, and a violation is a compile error at the call, even if the call never runs:</p>""",
ex("constarg.w", [("w1", ["check", "constarg.w"])]),
"""<p>This is how <code>fmt.print</code> checks its format strings, with no special case in the compiler. Its signature is</p>""",
snip("""pub print :: fn(w: *Writer, format: string, args: ..any) -> Error
    requires placeholders(format) == len(args)""", "std/fmt", "spec §18.4"),
"""<p><code>placeholders</code> is ordinary, pure W code. For a literal format and a listed argument list both sides are known at compile time, so passing the wrong number of arguments is a compile error:</p>""",
ex("fmtcount.w", [("w1", ["check", "fmtcount.w"])]),
"""<p>Only the count is checked statically. The argument types are formatted dynamically.</p>""",
)

section("traps", "Overflow and the trap report",
"""<p>Integer <code>+ - *</code>, unary minus, <code>/</code>, <code>%</code>, shifts and <code>cast</code> trap when the mathematical result
doesn't fit. Nothing wraps silently and nothing is undefined. When you want wrapping, use the explicit operators
<code>+% -% *%</code>. To test for overflow without trapping, use <code>add_checked</code>, <code>sub_checked</code> or <code>mul_checked</code>.
Floats follow IEEE and never trap.</p>""",
ex("overflow.w", [("w1", ["run", "overflow.w"])]),
"""<p>More kinds of trap:</p>""",
ex("traps2.w", [("w1", ["run", "traps2.w"])]),
ex("traps3.w", [("w1", ["run", "traps3.w"])]),
"""<p>An expression whose value is known at compile time is folded with the same run-time semantics, so if it would trap, you get a compile error instead.
In this program, <code>big + 2_000_000_000</code> involves a variable, so it is checked at run time:</p>""",
ex("ctover.w", [("w1", ["check", "ctover.w"])]),
"""<h3>The report format</h3>
<p>Trap reports are normative (spec §17.2), so every backend prints them identically:</p>""",
snip("""trap: <kind>: <message>
  at <path>:<line>:<col> in <function>
  condition: <source text>              (assert, audit, requires, ensures only)
  called from <path>:<line>:<col>       (requires only)""", None, "spec §17.2"),
"""<p>The kinds are <code>assert requires ensures panic bounds</code>, <code>string boundary</code>, <code>stale poison placeholder overflow
division shift cast unwrap</code>, <code>any type</code>, <code>bad free</code>, <code>frame region</code>, <code>stack overflow</code> and
<code>exit code</code>. A trap first flushes the runtime's buffered stdout and stderr, then writes the report to stderr and
terminates with status 134. It does not run defers or unwind.</p>""",
)

section("modules", "Modules and pub",
"""<p>A module is a directory, and all <code>.w</code> files directly inside it share one namespace. An import is just a constant:
<code>geo :: import "geo"</code>. A path beginning with <code>std/</code> refers to the standard library, and any other path is relative to
the project directory. Declarations are order-independent, and import cycles are allowed.</p>""",
ex(["shapes_app/main.w", "shapes_app/geo/geo.w"], [("w1", ["run", "shapes_app"])]),
"""<p>Everything is internal to its module unless marked <code>pub</code>, and that includes each <em>struct field</em>, independently of the
struct itself. Outside the module, an internal field can't be read, written or set in a literal. The zero value and copying are always allowed.
This gives you opaque types without methods or classes:</p>""",
ex("vis_app/main.w", [("w1", ["check", "vis_app"])], "geo/geo.w as above"),
"""<p>The two errors here are in different units (functions), so both are reported. Within one unit, the compiler reports only the first error.</p>""",
)

section("generics", "Generics",
"""<p>A parameter written <code>$T</code> is a compile-time parameter. It can be passed explicitly
(<code>list.List(int)</code>), inferred by matching the argument's type against a pattern such as
<code>[]$T</code>, <code>*List($T)</code> or <code>Pair($A, $B)</code>, or, in a result type, bound from the type the
call's result is stored into (<code>l: list.List(int) = list.init(a)</code>; for several results, each position's type:
<code>xs: []int</code> before <code>xs, err := mem.make(a, 10)</code>). Each distinct set of compile-time arguments gives one
instantiation, which is cached and checked in full.</p>
<p>A <strong>type function</strong> is a function that returns <code>type</code>. That is how generic types are written:
<code>List(T)</code>, <code>Map(K, V, hash)</code>, <code>Handle(T)</code>.</p>""",
ex("generics.w", [("w1", ["run", "generics.w"])]),
"""<p>W has no traits, interfaces or concepts. A <em>constraint</em> is a <code>requires</code> clause that mentions only compile-time
parameters, evaluated once per instantiation using type predicates (<code>type_info</code>, <code>is_zeroable</code>,
<code>size_of</code>, …):</p>""",
ex("generr.w", [("w1", ["check", "generr.w"])]),
"""<p>Generic functions are not values in v0, so you can't take their address. A value parameter can be any type that can be
materialised at compile time: <code>$N: int</code>, or even a function, as in <code>Map</code>'s <code>$hash</code>. Making the hash a
compile-time parameter keeps lookups as direct calls, so <code>map.get</code> stays pure and can be used in contracts.</p>""",
)

section("comptime", "Compile-time execution",
"""<p>The compiler evaluates these at compile time: every constant initialiser, every type expression, every
<code>$</code> argument, every type-function call, and every <code>#run e</code>. Any function can be called there,
including recursive and generic ones, and compile-time code is always fully checked.</p>""",
ex("comptime.w", [("w1", ["run", "comptime.w"])]),
"""<p><code>Matrix(2, 3)</code> is a type computed by ordinary code, and its <code>requires</code> clause becomes a compile error at the use site
if it fails. The results that can cross into the program are numbers, <code>bool</code>, <code>rune</code>, enums, errors,
strings, function values and aggregates of these. Pointers and slices can't cross, because compile-time memory isn't reachable from the program.</p>
<p>A trap during compile-time execution becomes a compile error, with the compile-time call stack:</p>""",
ex("cttrap.w", [("w1", ["check", "cttrap.w"])]),
"""<h3>Looking at types: <code>type_info</code></h3>
<p><code>type_info(T)</code> describes a type: a union with one variant per kind (<code>.integer</code>, <code>.record</code>,
<code>.pointer</code>, …), and accessors such as <code>field_info(T, i)</code> read the parts. A function with a <code>type</code>
parameter that is not <code>$</code> is <em>compile-time-only</em>: it may keep types in variables and loop over fields, and it
runs only at compile time, here in a <code>#run</code>. <code>std/meta</code> is written this way (<code>offset_of</code>,
<code>is_c_compatible</code>).</p>""",
ex("typeinfo.w", [("w1", ["run", "typeinfo.w"])]),
"""<h3>Embedding binary data: <code>bytes</code></h3>
<p>A <code>string</code> must be valid UTF-8, so binary data (a font, an icon, test vectors) needs another immutable view:
<code>bytes</code>. It has a string's layout and checks, but no UTF-8 invariant: <code>b[i]</code> is a <code>u8</code> you cannot assign,
slicing needs no boundary check, and <code>for</code> yields bytes. <code>cast(bytes, s)</code> views a string for free, and
<code>cast(bytes, a)</code> of a compile-time-known <code>[N]u8</code> puts the array into the program's read-only data,
which is how data computed at compile time is embedded. Views between <code>bytes</code> and <code>[]u8</code> need <code>unsafe</code>,
because the <code>[]u8</code> could write what the <code>bytes</code> promises is constant. (Spec §5.22.)</p>""",
ex("embed.w", [("w1", ["run", "embed.w"])]),
"""<h3>The compile-time System """ + LATER + """</h3>
<p><code>#system</code> will give code inside <code>#run</code> a sandboxed <code>System</code> whose file reads are recorded for caching.
It is specified (spec §13.4) but not implemented. w1 parses it and rejects it:</p>""",
ex("ctsystem.w", [("w1", ["check", "ctsystem.w"])], NOT_RUN),
)

section("macros", "Macros: code as data",
"""<p>A <em>macro</em> is an ordinary function that takes and returns <code>code</code>, the type of syntax trees.
<code>#quote(e)</code> and <code>#quote { … }</code> write code, <code>$(x)</code> inside a quote puts a value in (code, a string,
a type or a number), and <code>@m(args)</code> calls <code>m</code> at compile time with the <em>syntax</em> of its arguments and
splices the result in place of the call. A block after the call is one more code argument. Every expansion is marked by its
<code>@</code>, so nothing changes behind your back, and a program without <code>@</code>, <code>#quote</code> and <code>#insert</code>
pays nothing for them.</p>""",
ex("macros.w", [("w1", ["run", "macros.w"])]),
"""<p>Names are <em>hygienic</em>: a name written in a quote refers to the macro's own module and never captures (or
conflicts with) a name at the call site, so the <code>tmp</code> that <code>swap</code> declares is not the caller's <code>tmp</code>.
<code>std/ast</code> (spec §18.10) decodes code one level at a time into the plain union <code>ast.Node</code>, builds it with
<code>ast.make</code>, prints it (<code>ast.format</code>) and parses strings into it.
<code>#insert c</code> splices a code value computed elsewhere, such as a constant.</p>
<p>Because a macro gets the argument's syntax, it can show it. <code>std/check</code> uses that for test assertions that report
the operands' source and their values:</p>""",
ex("checks.w", [("w1", ["test", "checks.w"])]),
"""<p>Errors and traps in generated code point at the <code>@</code> that produced it (or at the argument's own text, when the
construct came from there). w1 adds notes: the position in the quote that wrote the construct and the chain of
invocations (<code>in the expansion of @m at …</code>); <code>w1 expand</code> prints what each invocation turned into, and
<code>--trace-ct</code> and <code>--lint-trace</code> show compile-time evaluations and a lint's queries.</p>
<h3>Macros at module scope</h3>
<p>An invocation can also stand at module scope, where its result is declarations. That is how W derives code from a type:
<code>std/enums</code>, <code>std/derive</code> (equality, hashing), <code>std/flags</code> and <code>std/soa</code> declare exactly the
names you write at the invocation, and your own macros do the same with <code>type_info</code> and quotes. Generated declarations
are ordinary ones: they can be used before the invocation, and errors in them point at the <code>@</code>.</p>""",
ex("derive.w", [("w1", ["run", "derive.w"])]),
"""<p><code>#tag value</code> before a declaration, field, enum member or union variant attaches a constant that macros read with
<code>ast.type_tag</code> and its siblings; <code>ast.doc</code> reads an item's doc comment and <code>ast.decl_of(T)</code> its declaration.</p>
<h3>Lints</h3>
<p>A lint is a W function that reads the <em>checked</em> program and reports diagnostics. <code>#lint l</code> enables it for
its module; after the program has checked without errors, the compiler runs it at compile time with a <code>lint.View</code>,
whose queries answer with the checker's results: types of expressions, what a name denotes, callees, tags, doc comments,
purity, expansions. Reports are warnings (the program still runs) unless the lint is <code>lint.deny(l)</code> or you pass
<code>--lint=deny</code>; <code>--lint=off</code> runs none. <code>std/lint</code> also has two ready ones,
<code>lint.discarded_errors</code> and <code>lint.documented</code>.</p>""",
ex("lints.w", [("w1", ["run", "lints.w"]), ("w1", ["run", "--lint=deny", "lints.w"])]),
)

section("tests", "Tests",
"""<p>Tests are part of the language. A <code>test "name" { … }</code> block sits at module scope, may take
<code>(sys: *System)</code>, and isn't callable from the program. <code>w1 test</code> runs every test of the root module in
source order (<code>--all</code> runs the tests of every project module). A trapping test fails without stopping the run.</p>""",
ex("tests.w", [("w1", ["test", "tests.w"])]),
"""<p>The second failure is a real lesson: <code>%</code> takes the sign of the dividend, so <code>-7 % 2</code> is <code>-1</code>.
Each failure prints the full trap report, and the output a failed test wrote appears between <code>--- output</code> and
<code>---</code>. The output of passing tests is not shown. The test <code>System</code> has real files and a real clock, captured
stdout and stderr, and the leak-checking allocator shown in <a href="#memory">Memory</a>. Tests run in debug mode, so audits are enabled.</p>""",
)

section("instrumentation", "Instrumentation and profiling",
"""<p>Profiling is a library: <code>std/prof</code>'s macros. <code>@prof.zone("name") { … }</code> times a block,
<code>@prof.count("name", n)</code> adds to a counter, and <code>@prof.zoned("name", fn(…) { … })</code> times a whole function.
Under <code>--instrument=off</code> (the default) they expand to their block or to nothing, so they cost nothing; when on, they
record events into a buffer the runtime owns, which doesn't count as an observable effect, so they don't make a function impure.
They are built on three small language primitives: <code>build_option("instrument")</code>, the static registries
(<code>static_id(prof.Zone, "name")</code>, whole-program ids for names) and the intrinsics <code>prof.now</code> and
<code>prof.record</code>.</p>""",
ex("instr.w", [("w1", ["run", "instr.w"]),
               ("w1", ["run", "--instrument=zones", "--profile-summary=-", "instr.w"])]),
"""<p>The summary is deterministic: it has counts and no timings, so it is identical across runs, backends and thread counts,
and the conformance suite tests it. <code>--trace-out=PATH</code> writes Chrome trace-event JSON, which opens in Perfetto or
<code>chrome://tracing</code>:</p>""",
run_block([("w1", ["run", "--instrument=zones", "--trace-out=trace.json", "instr.w"]),
           ("sh", ["head", "-n", "5", "trace.json"])]),
"""<p>Function-level instrumentation (<code>--instrument=functions</code>), a sampling profiler that walks the frame-pointer chain
(<code>--profile=sample</code>), compiler self-profiling and a profiling allocator are """ + LATER + """.</p>""",
)

section("cinterop", "C interop and the C target",
"""<p><code>#foreign "symbol" unsafe fn(…) -&gt; T</code> declares a C function. The type must be an <code>unsafe fn</code> with
C-compatible parameter and result types (integers, floats, <code>bool</code>, <code>rawptr</code>, C-compatible structs and arrays), and calls
must be inside <code>unsafe</code>. W layout already is C layout, so structs need no annotations. <code>std/c</code> provides
<code>c.int</code>, <code>c.size_t</code> and so on, and <code>c.cstring</code> makes a NUL-terminated copy of a string.</p>""",
ex("ffi.w", [("w1", ["run", "ffi.w"]),
             ("w1", ["build", "--target=c", "-o", "ffi.c", "ffi.w"]),
             ("sh", ["cc", "-std=c89", "-pedantic-errors", "-O2", "-o", "ffi", "ffi.c", "-lm"]),
             ("exe", ["./ffi"])]),
ex("ffi_safe.w", [("w1", ["check", "ffi_safe.w"])]),
"""<h3>The C target</h3>
<p><code>w1 build --target=c</code> writes the whole program, with its runtime, as <em>one strict-C89 file</em> that compiles
with <code>-std=c89 -pedantic-errors</code>. It is a general-purpose backend for portability and distribution, not only a
bootstrap device. Every W check is emitted before the operation it guards, so no C undefined behaviour is reachable from
safe W code. A program built this way behaves exactly like the interpreted one, down to the bytes of its trap reports.
It can even be built on a C compiler with no 64-bit integer type (<code>-DW_EMULATE_I64</code>).</p>""",
run_block([("w1", ["build", "--target=c", "-o", "hello.c", "hello.w"]),
           ("sh", ["cc", "-std=c89", "-pedantic-errors", "-O2", "-o", "hello", "hello.c", "-lm"]),
           ("exe", ["./hello"]),
           ("sh", ["wc", "-l", "hello.c"])]),
"""<p>Plain <code>w1 build -o hello hello.w</code> does both steps: it writes <code>hello.c</code>, runs the C compiler
(<code>--cc=</code>, else <code>$CC</code>, else <code>cc</code>) through the <code>System</code>'s <code>Process</code>
capability, and removes the C file. <code>#export</code> (W functions callable from C) and C
variadic functions are """ + LATER + """.</p>""",
)

section("native", "The native target",
"""<p><code>w1 build --target=linux-aarch64</code> goes from the IR straight to A64 machine code and writes one static ELF
executable: no assembler, no linker, no libc. The runtime (allocator, traps, files, the trap reports) is itself written in W
(<code>std/rt</code>), on raw Linux system calls. The checks are the same as on the other backends, and so are the trap reports.</p>""",
ex("native.w", [("w1", ["build", "--target=linux-aarch64", "-o", "fib", "native.w"]),
                ("sh", ["file", "fib"]),
                ("exe", ["./fib"])]),
"""<p>The output is executable straight away: the driver opens it with <code>OpenMode.write_executable</code>.
Code generation is deliberately simple for now (linear-scan register allocation and a few local combinations).
<code>#foreign</code> is not available on this target yet: it needs dynamic linking and the C ABI at the boundary.
An x86-64 backend is """ + LATER + """.</p>
<h3>Code per target</h3>
<p><code>build_option("target")</code> is a compile-time string (<code>"linux-aarch64"</code>, <code>"c"</code> or <code>"interp"</code>), and an
<code>if</code> whose condition is known at compile time keeps only the branch it selects, although both are checked on every target.
This is how the library's OS layers choose between <code>raw.syscall</code> on native Linux and <code>#foreign</code> POSIX calls on the C target.
The bit and float operations of <code>std/bits</code> and <code>std/math</code> are plain W with exact IEEE results, so they print the same bits everywhere:</p>""",
ex("target.w", [("w1", ["run", "target.w"]),
                ("w1", ["build", "--target=linux-aarch64", "-o", "target", "target.w"]),
                ("exe", ["./target"])]),
)

section("concurrency", "Concurrency " + "[later]",
"""<p class="callout">Everything in this section is specified (spec §15) but <strong>not implemented</strong>. w1 rejects it with
<code>E0001</code>, and the examples are taken from the spec, without output.</p>
<p>W has two structured, fork-join constructs, both run by a thread-pool capability. The <strong>parallel loop</strong> splits
its iterations into at most 256 chunks determined by <code>n</code> alone, and reductions combine the chunk results in chunk
order. So results, even floating-point sums, are deterministic regardless of the thread count.</p>""",
snip("""pub dot :: fn(pool: *thread.Pool, a: []f64, b: []f64) -> f64
    requires len(a) == len(b)
{
    total: f64 = 0
    parallel(pool) for i in 0..len(a) reduce(+) total {
        total += a[i] * b[i]         // a, b are read in place
    }
    return total                     // deterministic: chunked, combined in order
}

pub scale :: fn(pool: *thread.Pool, out: []f64, xs: []f64, k: f64) {
    parallel(pool) for i in 0..len(xs) {
        out[i] = xs[i] * k           // own-slot write
    }
}""", "spec §22.8", NOT_RUN),
"""<p>The compiler makes data races impossible with one rule, <em>frozen shared data</em>: everything reachable from variables
captured by a parallel body is read-only for the duration of the statement. Shared values may be read and passed to (inferred-)pure
functions. The only writes allowed are to the iteration's own slot <code>out[i]</code>, to reductions and to atomics.</p>
<p><strong>Worker arenas.</strong> <code>worker(w, scratch)</code> gives each worker its own arena, <code>w.alloc</code>, inside a
caller-owned <code>thread.Scratch</code>. Memory allocated there outlives the loop and is freed by resetting the scratch, which is a
generation bump, so stale uses trap.</p>""",
snip("""parallel(pool) for i in 0..len(texts) worker(w, scratch) {
    tree, err := parse(w.alloc, texts[i])    // allocate in this worker's arena
    ...
}""", "spec §22.8", NOT_RUN),
"""<p><strong>Task blocks.</strong> Each statement of a <code>parallel(pool) { … }</code> block is a task. A task may also receive an
<em>exclusive</em> slice of plain data, which is checked at run time to be disjoint from the other tasks' slices, so it can be mutated:</p>""",
snip("""lo := xs[..mid]
hi := xs[mid..]
parallel(pool) {
    sort(lo)
    sort(hi)
}""", "spec §22.8", NOT_RUN),
"""<p>What w1 says today:</p>""",
ex("par.w", [("w1", ["check", "par.w"])], NOT_RUN),
"""<p>On the C target, the plan is that parallel statements run sequentially and in order, which the spec already permits.</p>""",
)

section("toolchain", "The toolchain and the bootstrap chain",
"""<table>
<tr><th>Command</th><th>What it does</th></tr>
<tr><td><code>w1 check [--lib] prog</code></td><td>load, parse and type-check; exit 0 or 1</td></tr>
<tr><td><code>w1 run [flags] prog [args…]</code></td><td>check, then run <code>main</code> in the IR interpreter; exit with <code>main</code>'s result, or 134 after a trap</td></tr>
<tr><td><code>w1 test [--all] prog</code></td><td>run the <code>test</code> blocks</td></tr>
<tr><td><code>w1 build --target=c [-o out.c] prog</code></td><td>write the program as one C89 file (<code>--test</code> writes the test runner instead)</td></tr>
<tr><td><code>w1 build --target=linux-aarch64 -o exe prog</code></td><td>write a static aarch64 Linux executable</td></tr>
<tr><td><code>w1 dump-ir</code>, <code>lex</code>, <code>parse</code>, <code>dump-ast</code></td><td>debugging views</td></tr>
</table>
<p>Common flags: <code>--release</code> (turns audits off; every other check stays on in every mode), <code>--audit=on|off</code>,
<code>--diag-format=codes</code> (one <code>path:line:col: CODE</code> line per error, for tools and the conformance suite),
<code>--ct-steps=N</code>, <code>--instrument=zones</code>, <code>--trace-out</code> and <code>--profile-summary</code>. The standard library is found
through <code>--std DIR</code> or <code>$W_STD</code>.</p>
<h3>The bootstrap chain</h3>
<ol>
<li><strong>w1</strong> (<code>compiler/src</code>, about 32k lines of W) is the self-hosted compiler. It was written from the spec and the conformance suite alone, without reading the code of the first compiler (a hand-written C89 prototype, since deleted), to show that the spec is enough to rewrite the compiler from.</li>
<li><strong><code>bootstrap/w1.c</code></strong> is w1 translated to C by itself, and it is committed. It is a fixed point: w1 built from it regenerates it byte for byte. A machine with nothing but a C89 compiler builds W with
<code>cc -std=c89 -O2 -o w1 bootstrap/w1.c -lm</code>.</li>
<li>The <strong>conformance suite</strong> (over a thousand programs, each tagged with the spec rule IDs it covers) runs on every backend. w1 built by its native code generator must write the same <code>bootstrap/w1.c</code>, and so must w1 built with the sanitizers: a differential test of two code generators on a 32k-line program.</li>
</ol>
<h3>How fast?</h3>
<p>w1 checking its own sources (and the parts of <code>std</code> they import) on the Raspberry Pi 5 that produced this page:</p>""",
run_block([("w1", ["check", "--stats", "compiler/src"], None, True)]),
"""<p>Translating all of w1 to C takes well under a second, too:</p>""",
run_block([("w1", ["build", "--target=c", "-o", "w1-self.c", "compiler/src"], None, True),
           ("sh", ["wc", "-l", "w1-self.c"])]),
"""<p>The goals are an aarch64 debug build of the compiler in under a second, and around 1M lines per second per core for the front end.</p>""",
)

section("status", "Implemented today vs planned",
"""<p>From the spec's v0 subset (§21), the README and the w1 README:</p>
<table>
<tr><th>Implemented in w1 (v0)</th><th>Planned """ + LATER + """</th></tr>
<tr><td>
<ul>
<li>the whole lexical structure and grammar, automatic semicolons, raw strings</li>
<li>all primitive types, arrays, slices, pointers, optionals with niche layout, structs, enums, tagged unions, <code>any</code>, <code>distinct</code>, <code>rawptr</code>, function values</li>
<li><code>if</code>/<code>while</code>/<code>for</code>/<code>switch</code> (including type switches), labels, <code>defer</code>, <code>unsafe</code></li>
<li>contracts with <code>old</code>, <code>audit</code>, inferred purity, compile-time and constant-argument <code>requires</code></li>
<li>errors as values, the must-use rule, error details <code>Error(D)</code>, the <code>else</code> clause, <code>diag.Sink</code></li>
<li>modules, <code>pub</code>, field visibility</li>
<li>generics, type functions, constraints</li>
<li><code>#run</code>, constant folding, fully checked compile-time execution</li>
<li>checked references, generations, boxed locals, arenas, <code>unsafe</code> and <code>std/raw</code></li>
<li><code>#foreign</code> C calls, the strict-C89 backend</li>
<li>the native linux-aarch64 backend: own A64 encoder and ELF writer, runtime in W</li>
<li>traps and their exact reports, <code>test</code> blocks with leak checking</li>
<li>instrumentation with <code>std/prof</code> (<code>@prof.zone</code>, <code>@prof.count</code>), build options, static registries, <code>--trace-out</code>, <code>--profile-summary</code></li>
<li>std: <code>core mem str io fs fmt time proc diag raw c pool list map bits math meta prof</code></li>
<li><code>type_info</code> and compile-time-only functions</li>
<li>code as data: <code>code</code>, quotes, <code>std/ast</code>, macros in expressions, statements and at module scope, <code>#insert</code>, tags, lints, <code>std/check</code>, <code>std/enums derive flags soa</code>, <code>std/lint</code></li>
<li><code>bytes</code>, binary data embedded from compile time; <code>build_option("target")</code> and code per target</li>
<li>self-hosting and the C89 bootstrap</li>
</ul></td><td>
<ul>
<li>the x86-64 backend; <code>#foreign</code> on the native target; an optimiser (SSA, check hoisting)</li>
<li><code>parallel</code> loops, task blocks, worker contexts, threads, atomics</li>
<li><code>#system</code> (the compile-time System), cross-build caching of <code>#run</code></li>
<li><code>#unchecked</code> blocks for profiled hot paths</li>
<li>error-return traces</li>
<li><code>switch</code> on strings</li>
<li><code>#export</code>, C variadic functions, dynamic imports</li>
<li>generic function values; property-based tests driven by <code>requires</code></li>
<li>build programs (<code>build.w</code>)</li>
<li><code>random</code>, <code>threads</code>, <code>net</code> and <code>ui</code> capabilities; the immediate-mode UI library and the rest of the batteries (JSON, HTTP, PNG, deflate, fonts…)</li>
<li>function instrumentation, the sampling profiler, compiler profiling, the profiling allocator</li>
</ul></td></tr>
</table>
<p>Each std module has a reference page in <code>docs/std/</code>, generated from its doc comments by <code>make std-docs</code>, with examples that run as tests; <code>std/STYLE.md</code> gives the conventions they follow.</p>
<p>The roadmap in <code>design.md</code> §16 lists, in order: the C89 prototype, the interpreter, the C emitter and self-hosting (done), the aarch64 backend and ELF writer with a runtime on raw Linux syscalls (done), then parallel loops and threads, and finally the UI.</p>""",
)
