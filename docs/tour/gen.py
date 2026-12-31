#!/usr/bin/env python3
"""Generates the Tour of W page (build/tour/index.html).

Every example in docs/tour/examples is copied to build/tour/work and run
there with the repository's own w1 and std; the real output is embedded.

    make tour                      # builds build/bin/w1 from bootstrap/w1.c first
    W1=compiler/build/w1 python3 docs/tour/gen.py
    python3 docs/tour/gen.py --check    # (make tour-check) fail unless every
                                        # command exits as expected.txt says
    python3 docs/tour/gen.py --update   # rewrite expected.txt (review the diff)

expected.txt has one line per command run, in page order: its exit status
and the diagnostic codes it printed, then the command. Each process gets
CPU_LIMIT seconds of CPU time.
"""
import difflib, html, os, re, resource, shutil, subprocess, sys, time

MODE = sys.argv[1] if len(sys.argv) > 1 else None
if MODE not in (None, "--check", "--update"):
    sys.exit("usage: gen.py [--check | --update]")
CPU_LIMIT = 120

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
TOUR = os.path.join(ROOT, "build", "tour")
EX = os.path.join(TOUR, "work")
W1 = os.path.abspath(os.environ.get("W1", os.path.join(ROOT, "build", "bin", "w1")))
ENV = dict(os.environ, W_STD=os.path.join(ROOT, "std"))

if not os.access(W1, os.X_OK):
    sys.exit(f"gen.py: no w1 at {W1} (run 'make bootstrap' or set W1)")
shutil.rmtree(EX, ignore_errors=True)
shutil.copytree(os.path.join(HERE, "examples"), EX)
os.symlink(os.path.join(ROOT, "compiler"), os.path.join(EX, "compiler"))

KEYWORDS = set("""assert audit break case continue defer distinct else ensures enum
error false fn for if import in none parallel pub reduce requires return struct
switch test true union unsafe while worker""".split())
LITERALS = {"true", "false", "none", "ok"}
TYPES = set("""bool i8 i16 i32 i64 int u8 u16 u32 u64 uint f32 f64 rune string
Error rawptr any type System Allocator NoDetail TypeInfo FieldInfo""".split())
BUILTINS = set("""len cast truncate bitcast to_any from_any any_is any_id
any_type_name unwrap min max abs add_checked sub_checked mul_checked size_of
align_of type_of type_name type_id type_info field_info member_info variant_info
param_info result_info is_zeroable
error_name error_message panic old""".split())

TOKEN = re.compile(r"""
 (?P<comment>//[^\n]*)
|(?P<string>"(?:\\.|[^"\\\n])*"|`[^`]*`)
|(?P<char>'(?:\\.|[^'\\\n])+')
|(?P<directive>\#[A-Za-z_]\w*)
|(?P<dollar>\$[A-Za-z_]\w*)
|(?P<number>\b(?:0x[0-9A-Fa-f_]+|0b[01_]+|0o[0-7_]+|\d[\d_]*(?:\.\d[\d_]*)?(?:[eE][+-]?\d+)?)\b)
|(?P<ident>[A-Za-z_]\w*)
""", re.X)


def highlight(src):
    out, pos = [], 0
    for m in TOKEN.finditer(src):
        out.append(html.escape(src[pos:m.start()]))
        text, kind = m.group(0), m.lastgroup
        cls = None
        if kind == "ident":
            if text in LITERALS:
                cls = "lit"
            elif text in KEYWORDS:
                cls = "kw"
            elif text in TYPES:
                cls = "ty"
            elif text in BUILTINS:
                cls = "bi"
            else:
                rest = src[m.end():m.end() + 4]
                if rest.startswith(" ::") or rest.startswith(" : "):
                    # declarations at the start of a line
                    line_start = src.rfind("\n", 0, m.start()) + 1
                    if src[line_start:m.start()].strip() in ("", "pub"):
                        cls = "decl"
        else:
            cls = {"comment": "com", "string": "str", "char": "str",
                   "directive": "dir", "dollar": "ty", "number": "num"}[kind]
        esc = html.escape(text)
        out.append(f'<span class="{cls}">{esc}</span>' if cls else esc)
        pos = m.end()
    out.append(html.escape(src[pos:]))
    return "".join(out)


def read(rel):
    with open(os.path.join(EX, rel)) as f:
        return f.read()


def code_block(src, caption=None, note=None):
    cap = ""
    if caption or note:
        cap = '<div class="cap">'
        if caption:
            cap += f'<span class="fname">{html.escape(caption)}</span>'
        if note:
            cap += f'<span class="note">{note}</span>'
        cap += "</div>"
    return f'<figure class="code">{cap}<pre><code>{highlight(src.rstrip())}</code></pre></figure>'


def run_cmd(kind, argv, extra_env=None, cwd=EX):
    env = dict(ENV, **(extra_env or {}))
    real = list(argv)
    if kind == "w1":
        real = [W1] + real
        shown = "w1 " + " ".join(argv)
    else:
        shown = " ".join(argv)
    if extra_env:
        shown = " ".join(f"{k}={v}" for k, v in extra_env.items()) + " " + shown
    merged = kind == "exe"
    t0 = time.monotonic()
    p = subprocess.run(real, cwd=cwd, env=env, stdout=subprocess.PIPE,
                       stderr=subprocess.STDOUT if merged else subprocess.PIPE,
                       preexec_fn=lambda: resource.setrlimit(resource.RLIMIT_CPU, (CPU_LIMIT, CPU_LIMIT)))
    run_cmd.elapsed = time.monotonic() - t0
    code = p.returncode
    if code < 0:
        code = 128 - code
    out = p.stdout.decode()
    err = "" if merged else p.stderr.decode()
    codes = sorted(set(re.findall(r"(?:error|warning)\[([^\]\s]+)\]", out + err)))
    RESULTS.append(" ".join([f"exit {code}"] + codes) + ": " + shown)
    return shown, out, err, code, merged


RESULTS = []


def run_block(cmds):
    parts = []
    for c in cmds:
        kind, argv = c[0], c[1]
        extra = c[2] if len(c) > 2 else None
        timed = len(c) > 3 and c[3]
        shown, out, err, code, merged = run_cmd(kind, argv, extra)
        seg = f'<div class="cmd"><span class="prompt">$</span> {html.escape(shown)}</div>'
        if out:
            label = "output" if merged else "stdout"
            seg += f'<pre class="out"><span class="lbl">{label}</span>{html.escape(out.rstrip())}</pre>'
        if err:
            label = "diagnostics" if ("error[" in err or "w1:" in err) else "stderr"
            seg += f'<pre class="out err"><span class="lbl">{label}</span>{html.escape(err.rstrip())}</pre>'
        if kind != "sh" or code != 0:
            cls = "ok" if code == 0 else "bad"
            t = f" &middot; wall time {run_cmd.elapsed:.2f} s" if timed else ""
            seg += f'<div class="exit {cls}">exit status {code}{t}</div>'
        parts.append(seg)
    return '<div class="run">' + "".join(parts) + "</div>"


def ex(files, cmds, note=None):
    """files: list of example-relative paths (or one); cmds: commands to run."""
    if isinstance(files, str):
        files = [files]
    blocks = [code_block(read(f), f, note if i == 0 else None) for i, f in enumerate(files)]
    return "".join(blocks) + run_block(cmds)


def snip(src, caption=None, note=None):
    return code_block(src, caption, note)


LATER = '<span class="tag later">[later]</span>'
V0 = '<span class="tag v0">implemented</span>'
NOT_RUN = 'not runnable today: <span class="tag later">[later]</span> feature'

SECTIONS = []


def section(sid, title, *body):
    SECTIONS.append((sid, title, "".join(body)))


exec(open(os.path.join(HERE, "content.py")).read())

toc = "".join(f'<li><a href="#{sid}">{html.escape(t)}</a></li>' for sid, t, _ in SECTIONS)
main = "".join(f'<section id="{sid}"><h2><a class="anchor" href="#{sid}">{html.escape(t)}</a></h2>{b}</section>'
               for sid, t, b in SECTIONS)

with open(os.path.join(HERE, "template.html")) as f:
    page = f.read()
page = page.replace("{{TOC}}", toc).replace("{{MAIN}}", main)
with open(os.path.join(TOUR, "index.html"), "w") as f:
    f.write(page)
print("wrote", os.path.join(TOUR, "index.html"), len(page), "bytes")

EXPECTED = os.path.join(HERE, "expected.txt")
got = [r + "\n" for r in RESULTS]
if MODE == "--update":
    with open(EXPECTED, "w") as f:
        f.writelines(got)
    print("wrote", EXPECTED)
elif MODE == "--check":
    with open(EXPECTED) as f:
        want = f.readlines()
    if got != want:
        sys.stdout.writelines(difflib.unified_diff(want, got, "expected.txt", "actual"))
        sys.exit("tour-check: FAIL: a command's exit status or diagnostics differ from docs/tour/expected.txt")
    print(f"tour-check: {len(got)} commands exit as expected")
