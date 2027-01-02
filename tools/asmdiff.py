#!/usr/bin/env python3
# asmdiff: the gate on what the error-return trace adds to native code
# (docs/design.md decision 91). OFF and ON are linux-aarch64 executables
# built from the same program with --error-trace=off and on, IR the output
# of `w1 dump-ir --target=linux-aarch64` for it with traces on: every
# function ON emits, with the code offset of each block.
#
# Per function (objdump -d; addresses, branch targets and immediates
# normalised), ON's code is aligned with OFF's after the trace calls (a bl
# to a wrapper, w_tr_*, and the movs of its operands) are taken out:
#
# - In blocks a success path reaches (from the entry, taking no error edge:
#   the failing side of a test of an Error against a constant, a nonzero
#   case of a switch on an Error) and fail with no constant error, ON may
#   add only a cbnz/cbz of a tested
#   trace op (trace_ret_if, trace_exit_if, trace_release_ok) and an ldr
#   from the frame of its operand when that is spilled; no trace call.
# - Blocks only errors reach may change freely (trace calls, branches).
# - Code the two share must be the same with the same registers, stack
#   slots and frame size: the register allocation is OFF's.
# - The out-of-line code after the blocks (the stubs) is compared as
#   multisets; ON's additions there must be trace calls and branches.
# - Each function's tests and calls must be as many as its IR's tested and
#   untested trace ops, and the IR must have no trace_enter or
#   trace_release, and no untested trace_ret or trace_exit other than of a
#   nonzero constant error, on a success path.
#
# Trace-free variants (the IRF_NOTRACE functions contract conditions
# call) are named as their function: ON's extra bodies of a name must each
# be OFF's. Exits 1 if anything is flagged.
#
#   python3 tools/asmdiff.py OFF ON IR
import subprocess, sys, re, collections, difflib

def funcs(path):
    out = subprocess.run(['objdump', '-d', '--no-show-raw-insn', path], capture_output=True, text=True).stdout
    fs = collections.OrderedDict(); cur = None
    for ln in out.split('\n'):
        m = re.match(r'^[0-9a-f]+ <(.*)>:$', ln)
        if m: cur = m.group(1); fs.setdefault(cur, []).append([]); continue
        m = re.match(r'^\s+([0-9a-f]+):\s+(.*)$', ln)
        if m and cur is not None:
            t = re.sub(r'\s*//.*$', '', m.group(2))
            t = re.sub(r'^bl\s+[0-9a-f]+ <([^>+]*)[^>]*>', r'bl <\1>', t)    # calls keep their callee
            t = re.sub(r'[0-9a-f]+ <[^>]*>', 'ADDR', t)
            # raw keeps the frame's offsets and size, for the allocation check
            nosp = r'(?<!\[sp, )(?<!\[x29, )(?<!sp, sp, )'
            raw = re.sub(nosp + r'#-?0x[0-9a-f]+|' + nosp + r'#-?\d+', 'IMM', t)
            t = re.sub(r'#-?0x[0-9a-f]+|#-?\d+', 'IMM', t)
            fs[cur][-1].append((int(m.group(1), 16), t.strip(), raw.strip()))
    return fs

# The comma-separated items of s at bracket depth 0.
def top(s):
    out = []; d = 0; cur = ''
    for ch in s:
        if ch in '([{': d += 1
        elif ch in ')]}': d -= 1
        if ch == ',' and d == 0: out.append(cur.strip()); cur = ''
        else: cur += ch
    if cur.strip(): out.append(cur.strip())
    return out

# The parameter types of function type ft (`fn(A, B) -> R`).
def params(ft):
    m = re.match(r'^(?:unsafe )?fn\(', ft)
    if not m: return []
    d = 0; i = m.end()
    for j in range(i, len(ft)):
        if ft[j] in '([{': d += 1
        elif ft[j] in ')]}':
            if d == 0: return top(ft[i:j])
            d -= 1
    return []

TESTED = ('trace_ret_if', 'trace_exit_if', 'trace_release_ok')

# The functions of the IR dump at path: name -> list (in code order) of
# dicts with the blocks and their offsets, the stubs' offset, the success
# blocks, the numbers of tested and untested trace ops and the misplaced.
def ir_funcs(path):
    fl = []; cur = None; blk = None
    for ln in open(path):
        m = re.match(r'^func (.+?) : (.*)$', ln)
        if m:
            cur = {'name': m.group(1), 'pty': params(m.group(2)), 'blocks': collections.OrderedDict(),
                   'at': {}, 'stubs': None}
            fl.append(cur); blk = None; continue
        m = re.match(r'^  (b\d+):(?: @(\d+))?$', ln)
        if m and cur:
            blk = m.group(1); cur['blocks'][blk] = []
            if m.group(2) is not None: cur['at'][blk] = int(m.group(2))
            continue
        m = re.match(r'^  stubs: @(\d+)$', ln)
        if m and cur: cur['stubs'] = int(m.group(1)); continue
        if cur and blk and ln.startswith('    '): cur['blocks'][blk].append(ln.strip())
    out = collections.OrderedDict()
    for f in fl:
        analyse(f)
        out.setdefault(f['name'], []).append(f)
    return out

def analyse(f):
    blocks = f['blocks']
    ty = {'%%%d' % (i + 1): t for i, t in enumerate(f['pty'])}; ck = {}
    nt = nu = 0
    for b, ins in blocks.items():
        for t in ins:
            m = re.match(r'^\((.*)\) = call', t)
            if m:
                for r in top(m.group(1)):
                    r = r.split(' ', 1)
                    if len(r) == 2: ty[r[0]] = r[1]
            m = re.match(r'^(%\d+) (\S+) = (.*)$', t)
            if m:
                ty[m.group(1)] = m.group(2)
                c = re.match(r'^const (\d+)$', m.group(3))
                if c and m.group(2) == 'Error': ck[m.group(1)] = int(c.group(1))
            op = t.split()[0]
            if op.startswith('trace_'):
                if op in TESTED: nt += 1
                else: nu += 1
    tests = {}
    for b, ins in blocks.items():
        for t in ins:
            m = re.match(r'^(%\d+) bool = (ne|eq) (%\d+), (%\d+)$', t)
            if m:
                x, y = m.group(3), m.group(4)
                k = ck.get(y, ck.get(x))
                if k is not None and (ty.get(x) == 'Error' or ty.get(y) == 'Error'):
                    tests[m.group(1)] = (m.group(2) == 'ne') == (k == 0)   # the true edge is the error one
    succ = collections.defaultdict(list)   # success edges
    for b, ins in blocks.items():
        if not ins: continue
        t = ins[-1]
        m = re.match(r'^br (%\d+), (b\d+), (b\d+)', t)
        if m:
            c = m.group(1)
            if c in tests: succ[b].append(m.group(3) if tests[c] else m.group(2))
            else: succ[b] += [m.group(2), m.group(3)]
            continue
        m = re.match(r'^switch (%\d+), \[(.*)\], (b\d+)', t)
        if m:
            cases = re.findall(r'(\d+): (b\d+)', m.group(2))
            if ty.get(m.group(1)) == 'Error':
                # the ok edge: case 0, or the default when no case lists 0
                z = [bb for k, bb in cases if k == '0']
                succ[b] += z if z else [m.group(3)]
            else:
                succ[b] += [bb for k, bb in cases] + [m.group(3)]
            continue
        if t.startswith('jmp'): succ[b] += re.findall(r'\b(b\d+)\b', t)
    seen = set(); st = ['b0'] if 'b0' in blocks else []
    while st:
        b = st.pop()
        if b in seen: continue
        seen.add(b); st += succ[b]
    bad = []; origin = set()
    for b in seen:
        nz = set(r for r, k in ck.items() if k != 0)
        for t in blocks[b]:
            m = re.match(r'^(%\d+) Error = mov (%\d+)$', t)
            if m and m.group(2) in nz: nz.add(m.group(1))
            op = t.split()[0]
            if op in ('trace_enter', 'trace_release'): bad.append((f['name'], b, t))
            elif op in ('trace_ret', 'trace_exit'):
                if t.split()[1].rstrip(',') not in nz: bad.append((f['name'], b, t))
                else: origin.add(b)
    # a block that fails with a constant error is an error path's start
    f['success'] = seen - origin; f['tested'] = nt; f['untested'] = nu; f['misplaced'] = bad
    # by code offset; of blocks at one offset (empty ones first) the last has the code
    f['starts'] = sorted((o, int(b[1:])) for b, o in f['at'].items())

# The IR block holding byte offset off of function f ('' before b0: the
# prologue, which every path runs).
def block_at(f, off):
    blk = ''
    for o, k in f['starts']:
        if o <= off: blk = 'b%d' % k
        else: break
    return blk

def on_success(f, off):
    blk = block_at(f, off)
    return blk == '' or blk in f['success']

path_ok = re.compile(r'^(cbnz|cbz)\s+w\d+, ADDR$|^ldr\s+[wx]\d+, \[(sp|x29)(, IMM)?\]$')
call_ok = re.compile(r'^mov\s+w10, w\d+$|^mov\s+w10, wzr$|^mov\s+x9, IMM$|^movk\s+x9, IMM, lsl IMM$|^bl\s+<w_tr_\w+>$')
stub_ok = re.compile(call_ok.pattern + r'|^b\s+ADDR$')
kinds = collections.Counter(); calls = collections.Counter(); errpath = collections.Counter()
tests = 0; bad = []; where = collections.Counter()

# Compares a body a of OFF with the body b of ON that IR function f is;
# returns the tests and the trace calls before the stubs.
def compare(name, a, b, f):
    global tests
    e0 = b[0][0]
    stubs = f['stubs'] if f['stubs'] is not None else float('inf')
    # the trace calls come out first: they cannot then mislead the alignment
    cut = set()
    for j in range(len(b)):
        if re.match(r'^bl\s+<w_tr_\w+>$', b[j][1]):
            cut.add(j); k = j - 1
            while k >= 0 and k not in cut and call_ok.match(b[k][1]) and not b[k][1].startswith('bl'):
                cut.add(k); k -= 1
    ft = fc = 0
    off_stub = collections.Counter(); on_stub = collections.Counter()
    for j in sorted(cut):
        t = b[j][1]; o = b[j][0] - e0
        if o >= stubs: on_stub[t] += 1; continue
        calls[t.split()[0]] += 1
        if t.startswith('bl'):
            fc += 1
            if on_success(f, o): bad.append((name, 'trace call on a success path', block_at(f, o), [t]))
    bk = [b[j] for j in range(len(b)) if j not in cut]
    js = len(bk)   # ON's first instruction of the stubs
    for j in range(len(bk)):
        if bk[j][0] - e0 >= stubs: js = j; break
    ta = [x[1] for x in a]; tb = [x[1] for x in bk]
    ops = difflib.SequenceMatcher(None, ta, tb, autojunk=False).get_opcodes()
    regions = []
    for op, i1, i2, j1, j2 in ops:
        if j1 >= js:   # ON's stubs and what OFF has there
            off_stub.update(ta[i1:i2]); on_stub.update(tb[j1:j2]); continue
        if j2 > js:    # across the start of ON's stubs: OFF's part counts as stubs
            if op == 'equal':
                regions.append(('equal', i1, i1 + js - j1, j1, js))
                off_stub.update(ta[i1 + js - j1:i2])
            else:
                regions.append(('insert', i1, i1, j1, js))
                off_stub.update(ta[i1:i2])
            on_stub.update(tb[js:j2]); continue
        regions.append((op, i1, i2, j1, j2))
    for op, i1, i2, j1, j2 in regions:
        if op == 'equal':
            # the same instructions, registers, stack slots and frame size
            for k in range(i2 - i1):
                if a[i1 + k][2] != bk[j1 + k][2]:
                    bad.append((name, 'allocation', [a[i1 + k][2]], [bk[j1 + k][2]])); break
            continue
        # the blocks of the change: of ON's instructions, or where OFF's
        # removed ones were (between ON's j1 - 1 and j1)
        offs = [bk[j][0] - e0 for j in range(j1, j2)]
        if op != 'insert':
            if j1 > 0: offs.append(bk[j1 - 1][0] - e0)
            if j1 < js: offs.append(bk[j1][0] - e0)
        if not any(on_success(f, o) for o in offs):
            for t in tb[j1:j2]: errpath[t.split()[0]] += 1
            if i2 > i1: errpath['(removed)'] += i2 - i1
            ft += sum(1 for t in tb[j1:j2] if re.match(r'^(cbnz|cbz)\s+w\d+, ADDR$', t))
            continue
        if op != 'insert':
            bad.append((name, op, ta[i1:i2][:4], tb[j1:j2][:4])); continue
        # an insertion next to instructions it repeats could have been
        # aligned there instead: if one such place is in blocks only errors
        # reach, it is error-path code
        alt = None
        for step in (1, -1):
            k1, k2 = j1, j2
            while True:
                if step == 1 and k2 < js and tb[k1] == tb[k2]: k1 += 1; k2 += 1
                elif step == -1 and k1 > 0 and tb[k1 - 1] == tb[k2 - 1]: k1 -= 1; k2 -= 1
                else: break
                if not any(on_success(f, bk[j][0] - e0) for j in range(k1, k2)): alt = (k1, k2); break
            if alt: break
        if alt:
            for t in tb[j1:j2]: errpath[t.split()[0]] += 1
            ft += sum(1 for t in tb[j1:j2] if re.match(r'^(cbnz|cbz)\s+w\d+, ADDR$', t))
            continue
        for j in range(j1, j2):
            t = tb[j]
            o = bk[j][0] - e0
            if not on_success(f, o):
                errpath[t.split()[0]] += 1
                if re.match(r'^(cbnz|cbz)\s+w\d+, ADDR$', t): ft += 1
            elif t.startswith('cb') and path_ok.match(t):
                tests += 1; ft += 1; kinds[t.split()[0]] += 1
            elif t.startswith('ldr') and path_ok.match(t) and reload_ok(a, bk, j):
                where[name] += 1; kinds['ldr'] += 1
            elif copied_block(f, a, bk, j1, j2, j, e0):
                kinds['(a block of OFF, copied)'] += 1
            else:
                bad.append((name, 'success path', block_at(f, o), [t]))
    for t, c in (on_stub - off_stub).items():
        if not stub_ok.match(t): bad.append((name, 'stub', [], [t]))
    for t, c in (off_stub - on_stub).items():
        bad.append((name, 'stub removed', [t], []))
    return ft, fc

# May ON's added ldr bk[j] be a tested op's reload: of a stack slot OFF
# also stores to (a result spilled with traces off too), into the register
# the next instruction tests?
def reload_ok(a, bk, j):
    m = re.match(r'^ldr\s+([wx])(\d+), (\[(?:sp|x29)(?:, #-?\w+)?\])$', bk[j][2])
    if not m or j + 1 >= len(bk): return False
    n = re.match(r'^(cbnz|cbz)\s+w(\d+), ADDR$', bk[j + 1][1])
    if not n or n.group(2) != m.group(2): return False
    return any(re.match(r'^(str|stp)\s.*' + re.escape(m.group(3)) + '$', x[2]) for x in a)

# Is ON's inserted instruction bk[j] part of a whole block of ON, all of
# it inserted (j1..j2), that is a copy of code of OFF: a success path
# that runs it runs as many instructions as OFF's (a return block split
# by the trace's release)?
def copied_block(f, a, bk, j1, j2, j, e0):
    blk = block_at(f, bk[j][0] - e0)
    ks = [k for k in range(len(bk)) if block_at(f, bk[k][0] - e0) == blk]
    if not ks or ks[0] < j1 or ks[-1] >= j2: return False
    seq = [bk[k][2] for k in ks]; ra = [x[2] for x in a]
    return any(ra[i:i + len(seq)] == seq for i in range(len(ra) - len(seq) + 1))

if len(sys.argv) != 4:
    sys.exit('usage: asmdiff.py OFF ON IR')
off, on, ir = funcs(sys.argv[1]), funcs(sys.argv[2]), ir_funcs(sys.argv[3])
variants = 0; checked = 0
misplaced = [x for fl in ir.values() for f in fl for x in f['misplaced']]
for name, la in off.items():
    lb = on.get(name)
    if lb is None: continue
    fl = ir.get(name)
    if fl is None:
        # not W code (the entry stub, memmove, memset): the same code
        if [[x[2] for x in y] for y in la] != [[x[2] for x in y] for y in lb]: bad.append((name, 'not in the IR, and changed', [], []))
        continue
    if len(fl) != len(lb):
        bad.append((name, 'bodies in ON and in the IR', [], [len(lb), len(fl)])); continue
    pairs = list(zip(lb, fl))
    if len(la) != len(lb):
        # ON's extra bodies: trace-free variants, each OFF's code
        if len(la) != 1:
            bad.append((name, 'bodies', [len(la)], [len(lb)])); continue
        ra = [x[2] for x in la[0]]
        same = [k for k in range(len(lb)) if [x[2] for x in lb[k]] == ra and fl[k]['tested'] + fl[k]['untested'] == 0]
        if len(same) < len(lb) - 1:
            bad.append((name, 'a trace-free variant differs', [], [])); continue
        drop = set(same[:len(lb) - 1]); variants += len(drop)
        pairs = [pairs[k] for k in range(len(lb)) if k not in drop]
    ft = fc = nt = nu = 0
    for a, (b, f) in zip(la, pairs):
        x, y = compare(name, a, b, f); ft += x; fc += y; nt += f['tested']; nu += f['untested']
    checked += 1
    if [ft, fc] != [nt, nu]: bad.append((name, 'ir', ['tested/untested', [nt, nu]], [ft, fc]))
only_on = [n for n in on if n not in off]
for n in only_on:
    if n not in ir and not n.startswith('w_tr_'): bad.append((n, 'only in ON and not in the IR', [], []))
print('functions', len(off), 'checked against the IR', checked, 'trace-free variants', variants)
print('success paths: added', dict(kinds), 'tests', tests, 'ldr in', dict(where))
print('error paths: trace calls', dict(calls), 'other changes', dict(errpath))
print('IR functions', sum(len(x) for x in ir.values()), 'untested trace ops on success paths', len(misplaced))
for x in misplaced[:20]: print(' ', x)
print('flagged', len(bad))
for x in bad[:40]: print(' ', x)
print('only in ON:', len(only_on), only_on[:20])
sys.exit(1 if bad or misplaced else 0)
