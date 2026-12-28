# ci/

The scripts the workflows run. One copy of each: a workflow copies the file from here instead of
carrying its own base64 copy of it. `v1-build.yml` used to carry the audit script as a blob, and a
stray quote in that copy killed both audit jobs with `exit code 2` while the readable file sitting
next to it was correct. A second hand-made copy is the one that rots, and it is the one nobody reads.

## A field that measures something adjacent to its name

Every defect worth fixing on 28 December 2026 was this one shape: a number that was not wrong, and
was not the thing its name promised. Four of them, in one evening:

| what it said | what it measured |
|---|---|
| `items=إغلاق الورقة` | the labels on clickable nodes, not the labels on the sheet (10 of them) |
| `last_call_at: null` | a memo of a failed read, replayed as current state |
| `no_point=36` | every tap that went through `resolve_tap`, counted before any point existed; all 36 carried a point, passed at `tap_at` |
| `gate: pass` | a script that defined its check and exited 0, because the workflow called it as a program |

None of them lied about a number. Each counted something one step to the side of its own name, and a
number beside a name is read as the name. The fix is never "be more careful": it is to print the
count next to the list it counted (`items=<n> = <names>`), to make the test enter through the same
door as the caller, and to move a count to the place where the answer exists rather than where the
function is called.

When a field is added here, write down what it counts in the same line it prints. A number alone
cannot be argued with, which is exactly why it goes unnoticed.

## Commit messages in this history are not reliable

Several commits made through the GitHub web editor in December 2026 carry auto-generated messages:
"Add tap.py for processing XML node bounds", "Update print statement from 'Hello' to 'Goodbye'",
"Refactor YAML validation in check-workflows.py". Each describes something other than what the commit
actually does. The file contents were checked byte for byte against the local copy with `cmp` at the
time; the message was not checked and not written by the person who made the change.

Read the diff, not the message.

## How a file over ~180 KB gets into the repo

The web editor will not take a whole-file fill of `ci/emu-audit5.sh` (189,334 B). The fill times out
at the editor tool's own 15-second dispatch limit, twice in a row on 28 December 2026, and that limit
cannot be raised from outside the tool. The upload page does take it: `/upload/main/ci` commits the
same bytes in one step, and leaves the default message "Add files via upload".

Two size limits sit on the editor path, both measured on that file:

| limit | value | how it shows |
|---|---|---|
| the fill itself | about 180 KB | `browser command timed out after 15s during element resolution or input dispatch` |
| the fill's value field | 262,145 B | refuses the value outright |

So anything over roughly 180 KB goes in by upload, not by the editor, and its commit message will be
a default one. The bytes are still checkable: read the blob at `raw/<sha>/<path>`, not `raw/main/`,
and compare it with the local copy.

## Three ways a stale copy said it was current

All three happened on 28 December 2026, and all three are the same defect at different altitudes:
something presented old state as current state, and nothing that read it could tell.

| what was read | what it claimed | what it was |
|---|---|---|
| `raw/main/ci/emu-audit5.sh` | the file on main | a cached copy from before the last commit - it served a stale version twice |
| a memo of a failed read | the current state of a file | the state at the moment of the failure, kept and reused |
| a local copy of `ci/emu-audit5.sh` (190 KB) | the file in the repo | a copy taken before commit `2e69a592`, so the commit built on it silently reverted that commit's one line |

The third is the expensive one: the file was correct, the change was correct, the commit message was
correct, and a line approved three hours earlier was gone. Run #164 shows the loss in its own summary
- `finish_note[reply-error]: count=1 ... finish_reason=` with no `evidence_dump=`, while #163 has the
same line carrying one.

The habit that covers all three: **read the thing you are about to build on from the place that owns
it, at the moment you build on it.** `raw/<sha>/`, the API for the run you are judging, the repo for
the file you are about to edit. A copy is a claim about the current file that nothing checks.

## check-workflows.py

    python3 ci/check-workflows.py [workflow.yml ...]

Hands every `run:` body and every `ci/*.sh` to `bash -n`, refuses a duplicate YAML key, and refuses a
multi-line emulator `script:`. It prints how many run blocks it parsed and fails on zero, and it
fails rather than passing when PyYAML is missing. With no arguments it reads every workflow; the
`lint` job in `v1-build.yml` names the two that ship, because the repo also holds 106 scratch
workflows and a gate that fails on all of them gets switched off.
