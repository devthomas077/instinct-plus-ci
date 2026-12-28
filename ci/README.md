# ci/

The scripts the workflows run. One copy of each: a workflow copies the file from here instead of
carrying its own base64 copy of it. `v1-build.yml` used to carry the audit script as a blob, and a
stray quote in that copy killed both audit jobs with `exit code 2` while the readable file sitting
next to it was correct. A second hand-made copy is the one that rots, and it is the one nobody reads.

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

## check-workflows.py

    python3 ci/check-workflows.py [workflow.yml ...]

Hands every `run:` body and every `ci/*.sh` to `bash -n`, refuses a duplicate YAML key, and refuses a
multi-line emulator `script:`. It prints how many run blocks it parsed and fails on zero, and it
fails rather than passing when PyYAML is missing. With no arguments it reads every workflow; the
`lint` job in `v1-build.yml` names the two that ship, because the repo also holds 106 scratch
workflows and a gate that fails on all of them gets switched off.
