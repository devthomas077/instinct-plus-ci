# I+ native — defects

A defect here is something the app does **to the person using it**. Each entry says what that person
sees, what the evidence is, and what is still open. Measurement defects in the audit belong in the
run's own summary, not here.

## D1. The failure note says 12 seconds, and the person waits 30 (found 31 Dec, from run 52864356608)

- **What the person sees:** after a reply that never arrives, the app prints
  «الموديل ماردّش في ١٢ ثانية. جرّب تاني أو اختار موديل تاني.» — a twelve-second number.
- **What actually happens:** the note appears **30,240 ms** after the send. Run 52864356608 (#197)
  measured it: `timing[hang]: 30240 ms`, with `hang note seen` at 00:18:48 for a tap at 00:18:18.
  The app gives up on the first attempt at ~12 s and starts a second one; the note is printed only
  after the second attempt has also failed. So the number in the sentence describes neither the wait
  nor the thing that ended it.
- **Why this is a content defect and not a layout one:** the sentence tells the reader a fact about
  their own experience, and that fact is wrong. Someone who read "12 seconds" and then waited 30 will
  trust the number over their own memory the next time.
- **Not fixed.** Two ways out, and the choice is not this file's to make: either the number in the
  sentence matches what the person actually waits, or the note is shown after the first attempt really
  has failed instead of after the second.
- **Evidence:** `frames/v1-reply-hang.png`, `frames/v1-reply-hang-late.png`, `frames/timing.txt`
  (the `timing[hang]` line), and the audit log of run 52864356608.
- **This must not be closed by widening the audit's expectation.** That was done separately — the
  `reply-retry` frame was expecting this note at 13 s — and it says nothing about the sentence being
  right.

## The text baseline: 42 differences, by bucket, with the path that causes each

Recorded 31 Dec 2026 from run 52881571725 (#200). The published baseline is older than the seed, so the
first seeded run differed in 42 places. A count is not a diagnosis: each bucket names where the
difference is produced.

- **Step-numbering shift — 19 lines.** The dumps are named by the tap that follows them:
  `ci/emu-audit5.sh`, `tap_at` increments `STEP_N` and `fresh_dump "before-$STEP_N"` writes
  `ui-before-<N>.xml`. The seed adds eight taps at steps 16–23, so every later number now names a
  different screen. The name is positional, so the name is not an identity.
- **Steps that did not exist — 12 lines (`ui-before-43..53`).** Same path: the flow is eleven steps
  longer than when the baseline was written, and the baseline has no entry for those numbers.
- **Seed output — 7 lines.** `seed_models()` in `ci/emu-audit5.sh` (added in 4df84f7) adds three models
  through the app's own add-model screen. The screens it produces (`ui-models-seeded`, the model chip
  `ui-chat-chip` carrying `seed-1..3`) and the counters in `ui-stats` (`0,5` → `1,10,9`) are its
  output, and they are what the seed exists to create.
- **One expectation of ours — 1 line (`ui-reply-retry`).** `ci/emu-audit5.sh`, the state table entry
  `reply-retry) WANT="${WAITING:-بيحاول يرد…}"`. Changed because run 52864356608 (#197) measured the
  failure note arriving at 30.2 s while the frame is shot at 13 s.
- **The clock — 3 lines (`ui-before-2`, `ui-chat-drawer`, `ui-drawer`).** The chat screen greets the
  reader by the time of day: «صباح الخير👋» in the morning, «لقد تأخر الوقت، اعتنِ بنفسك👋» late at
  night. Both strings are the app's own. Run #200 pinned the device hour to 09:30 and the greeting was
  still the late-night one, so the pin did not reach the moment the screen is drawn. The next run
  turns the device's auto-time switches off and prints the hour, the timezone, the offset and the
  `auto_time` value at three points. **If it still reads late-night at 09:30, this is an app defect
  and it gets its own entry above with the file and function that read the clock.**

**None of these is closed by changing `ci/text-gate.py`.** A nightly greeting at 09:30 is a real defect,
and teaching the gate to call it "time-dependent text" would be D1 all over again.

## A name that carries identity and position at once gets both wrong

Named 31 Dec 2026, after the before-dumps. `ui-before-16.xml` was an identity and a position in one
string: the 16th tap, and the screen that tap was aimed at. When the seed added eight taps at 16–23 the
position moved and the identity did not, so nineteen of the forty-two differences between the old
baseline and the first seeded run came from a name changing, not from the app changing. The name was
still true; it was true about a different screen.

- **The name is now an identity only:** `ui-before-3-tap.xml` is the third tap labelled `tap`,
  `ui-before-2-chat-drawer.xml` the second labelled `chat-drawer`. Adding a step elsewhere does not
  rename it.
- **The position moved to `frames/manifest.tsv`**, one line per dump written in the same breath as the
  dump itself: `filename · global_step · tap_index · label · ts`. A manifest built after the fact drifts
  from the files it describes, which is the fault it exists to prevent.
- **The rule:** if a name has to answer "which one is this" and "where is it", give it one of the two
  and put the other in a file. A name that answers both answers the wrong one the first time the flow
  changes.
