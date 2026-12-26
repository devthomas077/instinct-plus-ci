import re, sys

path, name, pkg = sys.argv[1], sys.argv[2], sys.argv[3]
try:
    lines = open(path, encoding="utf-8", errors="replace").read().split("\n")
except Exception as exc:
    print("anr[%s]: could not be read: %s" % (name, exc))
    raise SystemExit(0)

# A trace holds every process on the device. The block that matters starts at its own Cmd line, and
# only that block is read: the main thread of another app says nothing about this one.
start = None
for i, ln in enumerate(lines):
    if ln.startswith("Cmd line:") and pkg in ln:
        start = i
        break
if start is None:
    print("anr[%s]: no block for %s in the trace (%d lines)" % (name, pkg, len(lines)))
    raise SystemExit(0)

# Why the system took the trace is the first thing anyone asks, and it lives in the header, not in the
# block. It is printed before the stack, and it is printed even when the header is the only readable
# line: "Input dispatching timed out" and "Broadcast of Intent" are different bugs.
reason = "not named in the trace"
for ln in lines:
    m = re.match(r"^Reason:\s*(.+)$", ln.strip())
    if m:
        reason = m.group(1)[:160]
        break
cmd = "unknown"
for ln in lines[start:start + 4]:
    if ln.startswith("Cmd line:"):
        cmd = ln[len("Cmd line:"):].strip()[:120]
        break
print("anr[%s]: reason=%s" % (name, reason))
print("anr[%s]: process=%s" % (name, cmd))

block = []
for ln in lines[start:]:
    if block and ln.startswith("----- pid"):
        break
    block.append(ln)

# The main thread's line is the only one that answers the question: RUNNABLE or Blocked is a thread
# that is not coming back on its own, Native/WAITING on an empty looper is a thread that is idle and
# waiting for work. Everything after it is named to say which of the two it is.
main_i = None
for i, ln in enumerate(block):
    if ln.startswith('"main"') or ln.startswith('"main" '):
        main_i = i
        break
if main_i is None:
    print("anr[%s]: the trace has no main thread line (%d lines in the block)" % (name, len(block)))
    raise SystemExit(0)

head = block[main_i]
state = "unknown"
m = re.search(r"\b(RUNNABLE|Blocked|TIMED_WAITING|WAITING|Native|Sleeping)\b", head)
if m:
    state = m.group(1)
tid = "unknown"
mt = re.search(r"\btid=(\d+)", head)
if mt:
    tid = mt.group(1)
# The state and the thread id, not the header: the rest of that line is a row of pointers, and a
# pointer in a published file is noise at best.
print("anr[%s]: main_thread=%s tid=%s" % (name, state, tid))

SECRET = re.compile(r"https?://|token|Bearer|api[_-]?key|password|secret|/data/|@|\\|C:", re.I)
frames = []
for ln in block[main_i + 1:]:
    if ln.startswith("\n") or (ln and not ln.startswith(" ")):
        break
    s = ln.strip()
    if not s.startswith("at "):
        continue
    if SECRET.search(s):
        continue
    frames.append(s[:120])
    if len(frames) >= 5:
        break
if frames:
    for f in frames:
        print("anr[%s]: %s" % (name, f))
else:
    print("anr[%s]: no readable frame under the main thread line" % name)
