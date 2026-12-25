# Deploy rules

Rules learned the hard way on this repository. Each one is here because breaking it cost a run, a
wrong report, or a file someone had to clean up.

## Reading a run

1. **A run's state is read from the API — `status`, `conclusion`, `updated_at` — never from whether a
   frames folder exists.** Frames are published *after* the run finishes, so a missing folder says
   nothing about a running job. On 25 Dec a green run (#76, finished 08:03:31Z) was read as "hung"
   because its frames were not on the branch yet.
2. **"The build passed" is not a statement until it names the variant.** A delivery build never
   compiles the audit tree, so a green delivery build says nothing about audit-only code
   (`AuditRelay.kt`). Say `ui_audit` or `delivery`.
3. **"The run passed" is not "the screen is fine".** Every CI number is reported next to the frame
   that shows it, or the item is written "not proven visually".
4. **A second attempt is reported as "passed on the second attempt"**, never as a plain pass, and
   with the attempt count.

## Numbers in a report

5. **A check prints what it counted, and fails when it counted zero.** A guard that reads nothing
   proves nothing; a silent zero is worse than a red run.
6. **A check that fails on a name that does not exist is a broken check.** Look at the screen first,
   then write the check from what is really there. On 25 Dec a whole section asserted a control
   ("قائمة الموديلات") that the app does not have.
7. **A guard measures the thing it means to measure.** "The screen changed" is not "the row I want is
   there"; the row in the dump is.
8. **A removal is counted by what was removed**, not by "the file changed".
9. **Every artifact carries its own identity**: run id, conclusion, and time. A folder with only a
   commit sha cannot say which run wrote it.

## Commits

10. **Nothing is committed that was not run.** Shell: `bash -n` plus a test of both paths. Python:
    `ast.parse`. A patch that replaces text is tested for how many times the text occurs, before and
    after.
11. **Workflow edits are uploaded as whole files and verified by sha256** against the committed blob
    (`raw.githubusercontent.com/.../<sha>/.github/workflows/<file>`). The web editor silently drops a
    commit over ~256 KB.
12. **The public `frames` branch is an allow-list by name.** A screen is added only after a person
    has read it. `red-<run_id>` folders are diagnosis only and are never an index or a baseline.

## Runs

13. **No run without the owner's word, and one run at a time.**
14. **A flaky step gets at most one retry, and only when the failure is not the code's** — a network
    or repository failure, never a compile error or a failing test.
15. **An APK that reaches a phone carries the commit it was built from in its filename.**
