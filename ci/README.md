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

## check-workflows.py

    python3 ci/check-workflows.py [workflow.yml ...]

Hands every `run:` body and every `ci/*.sh` to `bash -n`, refuses a duplicate YAML key, and refuses a
multi-line emulator `script:`. It prints how many run blocks it parsed and fails on zero, and it
fails rather than passing when PyYAML is missing. With no arguments it reads every workflow; the
`lint` job in `v1-build.yml` names the two that ship, because the repo also holds 106 scratch
workflows and a gate that fails on all of them gets switched off.
