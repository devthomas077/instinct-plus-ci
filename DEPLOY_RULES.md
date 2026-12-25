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
10. **An element with no `contentDescription` in the state it is used in is an element that does not
    exist.** Proof: the model picker — with a model, `AutoAIIcon` carries no description and the dump
    shows `content-desc` empty; with no model, `Brain02` has one. The description is present in the
    wrong state and missing in the right one, and it must carry the information
    (`Chat model: <modelId>`), not the letter that is drawn.
11. **A directory listing from `contents/` is cached — count with `git/trees`.** Proof: counting
    `frames` with `contents/?ref=frames` gave 66 while the folder was there; `git/trees/frames` gave
    69. When a counter disagrees with a direct path that works, the counter is wrong.
12. **A frame whose md5 matches another frame is a state that was never reached.** Proof:
    `ui-chat-chip.xml` and `ui-open.xml` had the same md5, and the picture showed the same empty chat
    screen. Two names for one picture is one picture.

## Commits

13. **Nothing is committed that was not run.** Shell: `bash -n` plus a test of both paths. Python:
    `ast.parse`. A patch that replaces text is tested for how many times the text occurs, before and
    after.
14. **Workflow edits are uploaded as whole files and verified by sha256** against the committed blob
    (`raw.githubusercontent.com/.../<sha>/.github/workflows/<file>`). The web editor silently drops a
    commit over ~256 KB.
15. **The public `frames` branch is an allow-list by name.** A screen is added only after a person
    has read it. `red-<run_id>` folders are diagnosis only and are never an index or a baseline.

## Runs

16. **No run without the owner's word, and one run at a time.**
17. **A flaky step gets at most one retry, and only when the failure is not the code's** — a network
    or repository failure, never a compile error or a failing test.
18. **An APK that reaches a phone carries the commit it was built from in its filename.**
19. **An APK is never a public link.** Not a release asset, not a raw branch file: the repository is
    public, so any of those is downloadable by anyone with the URL. The APK travels as a file in the
    chat or through the worker room. Proof: on 25 Dec five releases in this public repository each
    carried a 70 MB APK asset, downloadable with no token; the `apk-v1.67.16-vc128` asset was removed
    and the release kept.
    **And it is never a release asset again.** On 25 Dec 2026 every APK asset was removed from this
    public repository: `apk-v1.67.16-vc128`, `vc127`, `vc126`, `vc125`, `vc124`, `vc123` — six
    releases, `assets: []` on each, checked through the API and not through the screen. The removal
    is Edit release, then Remove attached binary, then Update release; the release itself stays.
    A new APK reaches a phone as a file in the chat or through the worker room, and nowhere else.
20. **Nothing is pushed without a secret scan of the tree and of the history.** Both, before the
    push: `rg` over the working tree, then `git log -p --all` over every commit, looking for
    `x-read-token`, `read_token`, `room_token`, `sk-`, `ghp_`, `github_pat_`, `AKIA`,
    `BEGIN ... PRIVATE KEY`, `service_role`, `CLOUDFLARE_API_TOKEN`, and a literal `Bearer` longer
    than 24 characters. A finding is reported by name, file and commit, and is **not deleted**
    without the owner's word. The report says what the scan covered and what it did not: a branch
    that was not scanned is named as not scanned, never left to look clean. The scan on 25 Dec
    found nothing in this repository's tree (285 files) or its history (514 commits); the only
    match was the guard's own regex in `publish-frames.yml`.
21. **A build-time token is a token in a file that gets copied.** `-PbridgeToken` becomes
    `buildConfigField("String", "BRIDGE_TOKEN", ...)` in `app/build.gradle.kts`, so a build given
    one ships it inside the APK. A release build refuses to be built with a non-empty one: the
    guard throws at configuration time, and it is present at `26c399c`, `9eacd77` and `cf41108` —
    the three commits the six deleted APKs came from — which is why none of them carried a token.
    A build that is not a release and is given one never leaves CI as a file.
22. **No `set -x` in a CI step.** It prints every line with its arguments, so the first secret that
    ever lands in that block is printed into a public log. It comes out not because the block is
    clean today, but because it will not stay clean.
