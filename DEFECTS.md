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
- **The position moved to `frames/manifest.txt`**, one line per dump written in the same breath as the
  dump itself: `filename · global_step · tap_index · label · ts`. A manifest built after the fact drifts
  from the files it describes, which is the fault it exists to prevent.
- **The rule:** if a name has to answer "which one is this" and "where is it", give it one of the two
  and put the other in a file. A name that answers both answers the wrong one the first time the flow
  changes.

## D2. A diagnosis that was wrong: the greeting was missing, not late-night (corrected 31 Dec, from runs 52881571725 and 52889198401)

- **What was recorded on 31 Dec:** the greeting on `ui-before-2`, `ui-chat-drawer` and `ui-drawer` was
  described as a **late-night greeting on a clock reading 09:30**, from run 52881571725 (#200).
- **What the frames actually show:** those three dumps from #200 carry **seven text nodes and no
  greeting at all**. `المستخدم · سجل المحادثات · إنشاء الوسائط · محادثة · جديد · لا توجد محادثات ·
  المساعد الافتراضي`. There is no night greeting in them and nothing to call late.
- **What run 52889198401 (#201) shows:** `صباح الخير👋` in all three, which is the same value the
  published baseline holds (`text-baseline/texts.txt`: `ui-before-2.xml  صباح الخير👋`). So the line
  is back and the frames match.
- **Why the wrong reading matters:** "late-night greeting" points at the clock and at a time zone;
  "no greeting line" points at the screen that draws it. Two different investigations, and the second
  one is the true one. A diagnosis whose evidence does not support it is worse than no diagnosis.
- **The clock itself is fine and its boundaries are known.** `Greeting.kt` lines 21-24 read the hour:
  `5..11` morning, `12..17` afternoon, `18..22` evening, else night. Pinned at 09:30 the next boundary
  is 12:00, so a run pinned there has two and a half hours of margin before the words can change.
- **Not a defect in the app, and nothing to tell the person.** Recorded here because the correction
  belongs where the wrong claim was made.

## D3. The retry frame was photographed on a stopwatch (fixed 31 Dec, commit 59fbc6ef)

- **What was wrong:** `hang_test` took `reply-retry` after `sleep 13`, on the reasoning that the
  twelve-second first-token limit meant the second attempt would be under way. Run 52889198401 measured
  the failure line reaching the screen at **27,297 ms** (`timing[hang]: 27297 ms`), so at 13 s the frame
  caught the waiting line «بيحاول يرد…» while the baseline held the failure line. The frame flipped
  between two states that are both correct, and the flip read like an app change.
- **Why the provider was never the problem:** the audit build answers the chat from `AuditRelay`
  (`ci/patches/p10`), and the turn ending in `MODE4` is a socket that accepts the request and then says
  nothing for ninety seconds. The app's own bound fires and its own error line is drawn in every run.
  The failure is an input; only the moment of the photograph was left to chance.
- **The fix:** the frame is taken inside the existing bounded wait, at the moment the failure text is on
  the screen. If the text never arrives the step goes red naming the text it waited for, so a missing
  line cannot pass as a quiet success.
- **What this does not do:** it does not close **D1**. D1 is about the sentence saying twelve seconds
  while the person waits twenty-seven to thirty; moving when a frame is taken says nothing about that.
- **Expected change, written down so it is not chased as a regression:** because the greeting follows the
  hour, a run that crosses 12:00 (or 18:00, or 23:00) will publish different greeting text and the text
  gate will call it a difference. That is a real change in what the person sees, and it is the clock, not
  the app. A run pinned at 09:30 has until 12:00; a run that starts at 11:50 and lasts twenty minutes
  crosses the boundary inside its own audit, and the frames before and after will disagree with each
  other. Read the clock lines before calling a greeting difference a defect.

## D102. A wait shorter than the thing it waits for (family, recorded 31 Dec)

Not one defect but one shape, seen three times in one night. Each time the number was chosen before
anything was measured, and each time the check around it was shaped so the wrong number could not show:

1. **`sleep 13` for a line the app draws at 27,297 ms.** The `reply-retry` frame was taken at a fixed
   thirteen seconds on the reasoning that a twelve-second limit meant the second attempt would be under
   way. Run 52889198401 measured the failure line at 27,297 ms, so the frame photographed the waiting
   line while the baseline held the failure line, and the frame flipped between two correct states.
2. **A size threshold of `base + 400` for a body that shrinks.** Reported by the person running this
   work on 31 Dec as the second instance of the same shape. There is no run id for it in this file, and
   that is said here rather than implied: the claim is theirs, the evidence is not in this repository.
3. **`t0 + 20000` for a line measured at 27,297 and 30,240 ms.** The wait's own bound was below the
   duration it waited for. The old loop hid it by checking the text before the deadline, so it overshot
   twenty seconds and found the line on the runs where each dump happened to be slow. Run 52895564476
   (#202) broke at the deadline and failed — the first run where the number was allowed to be true.

**The rule that comes out of it:** a timeout is derived from a measured duration of the thing it waits
for, never chosen. Where nothing has been measured, the bound is generous and the failure line says
**the bound ran out**, how much of it elapsed, and what the screen last carried — because "the bound ran
out" is fixed by a longer bound, and "the app never drew the line" is an app defect, and one sentence
for both sends the reader to the wrong place.

**Why the third one was fixed with the logic that broke the first:** in all three the fix was a bigger
number. A bigger number is not a fix unless the sentence beside it says which of the two things
happened. That is what D3's message does now.

## D103. An output from a failed attempt is read as a successful one (family, recorded 31 Dec)

Third instance of one shape in a night. Each time a thing that *failed* left something behind that
looked like the thing that *succeeded*, and the next step read it without asking which it was:

1. **A 539-byte artifact from a failed build.** Run 52901275586 (#203) re-ran its failed jobs. Attempt 1
   failed and still uploaded `apk-uiaudit` — 539 bytes — because the upload step ran on `always()`.
   Attempt 2 built a real 235,741,604-byte artifact with the same name. The audit downloads by name, so
   it read the 539-byte leftover and failed with "no x86_64 release apk in this artifact". The guard was
   right; the sentence named the wrong cause. **The audit never reached the emulator, so attempt 2
   tested nothing.**
2. **`patch-probe` said published while the file was 404.** The summary line was written from the
   generation result rather than the publication result, so a file that never went out was reported as
   out.
3. **`libraryFetch` turned a 401 into a shape error.** A refused request was reported as a malformed
   answer, so the reader went looking for a parsing fault in a place that had never been reached.

**The rule:** an output carries the state of the attempt that produced it, or it is read as a success.
A failure that leaves something behind under the same name as a success is worse than a failure that
leaves nothing, because the next reader cannot tell.

**Where this one is fixed:** the upload step now runs only on `success()`, so a failed build leaves no
artifact; and the step that picks the APK has a 1 MB floor that says **"this artifact came from a failed
attempt"** rather than "no apk", because those are two different repairs.

## D104. When the capture point moves, its expectation moves with it (recorded 31 Dec, from run 52906696602)

The `reply-retry` frame was moved from "thirteen seconds after the send" to "the moment the failure
text is on the screen" (D3). The frame moved. The word the frame was checked against did not: line 1044
still read `reply-retry) WANT="${WAITING:-بيحاول يرد…}"`, so run 52906696602 photographed the failure
line and then failed with `state=reply-retry expect_failed - its own dump does not carry
'بيحاول يرد…'`. `colour: app_errors=1 total=1`, `unchecked_frames=1 names=[reply-retry]`.

**Fourth time in one night that a thing and the thing reading it drifted apart:** the artifact and the
step that downloads it by name (D103.1), the summary line and the publication result (D103.2), the 401
and the report that called it a shape error (D103.3), and now the frame and its expected word.

**The rule:** when a capture point changes, every expectation bound to it changes with it - and the
safest form is that the expectation takes its value **from the same constant the frame takes its state
from**, not from a second copy of it. `WANT="$NOTE"` is right for that reason, not because it changed a
string: the frame is shot when `$NOTE` is on the screen, so `$NOTE` is what the frame is checked for,
and there is no second place for the two to disagree.

**What this cost:** one run. What it would have cost unwritten: the same failure again on the next run,
with the frame looking correct in the picture and the check looking wrong in the log.

### The same shape, one level up: an apk named after the wrong commit (31 Dec, not fixed)

Run 52911976519 (#205) was dispatched to measure the audit at `c9d2cc0b`, and the branch head at that
moment was `088abc5c` - the same code plus one commit that only adds text to this file. The apk is named
after the head, so the file a person installs says `088abc5c` while everything measured inside it is
`c9d2cc0b`. Nothing was wrong with that run; the name is what is wrong.

That is the fault this section already describes, one level up: **the name has to identify the code
inside it, not the last commit that touched the branch.** A documentation commit and a Kotlin change
both move the head, and only one of them can change what the apk does.

**Not fixed on 31 Dec, on purpose.** The fix is a decision about how a build is dispatched (a pinned
sha rather than a branch), and it belongs in a change of its own rather than at the end of a night of
audit repairs. Written here so the next person does not have to rediscover it from an apk name.

## Not a defect: `[error]` on the reply is audit instrumentation (checked 31 Dec, run 52911976519)

The published frames from run 52911976519 carry `الرد اتقطع [error]` where the baseline carries
`الرد اتقطع`, in four frames: `ui-reply-error`, `ui-reply-wait`, `ui-reply-tool`,
`ui-reply-slow-typed`. It was reported to main as a leaked internal token on a sentence a person reads.
**That reading was wrong, and this entry exists so the wrong reading is not repeated.**

The line is added by the step **"A reply with no network, for the audit build only"**, inside the block
that returns early unless `ui_audit` is true:

- `text = stringResource(finishNoteText) + " [" + message.finishNote + "]"`, commented in the patch as
  *"audit build only: the value the handler received, verbatim"*.
- The same step opens with `if [ "${UI_AUDIT:-false}" != "true" ]; then echo "ui_audit=false: no audit
  provider was written" … exit 0`, and its own proof line is *"proved: the audit build answers the chat
  from inside the app, and only the audit build"*.

So a delivery APK shows `الرد اتقطع` alone; the bracketed value exists only in the build that
photographs it, so the audit can check the finish reason against a frame instead of a second guess.
**It is evidence, not a leak.** The difference against the baseline is that the baseline predates this
instrumentation - a stale reference, not a regression in the app.

**The rule this leaves:** instrumentation that a person would never see still lands in the text
baseline, and a baseline written before it will report it as new. Before calling a bracketed value a
leak, find the step that writes it and read its guard.

## D105. A check built on line order, in a file that is one line (found 31 Dec, from the #205 dumps)

Writing the finish-note attribution, the first version asked `grep -n 'text="MODE3"'` where in the dump
the turn was, and counted the notes after that line. Run against the real dumps from 52911976519 it
answered backwards: "no note after MODE3" failed and "one note after MODE3" passed, on a file where the
note sits before MODE3 and MODE3 has no note under it at all.

The reason is the file: a `uiautomator` dump is one long line. Every `grep -n` in it answers `1`, so
`tail -n +1` is the whole file and the count is the count of the entire dump. The check compared
nothing and passed or failed on the total.

Fixed by reading **byte offsets** (`grep -bo`, `tail -c +N`), and proved on the real dumps: the correct
expectations pass, the inverted ones fail, and a turn that is not in the dump fails instead of passing.

**The rule:** a check whose answer depends on the structure of its input has to be proved on that input,
not on a fixture that has the structure you assumed. The same fault as the substring gate one level
down: both compared something that was not the thing named in the sentence.

### `frame_dump_mismatch[reply-retry]`: fixed, not yet exercised (31 Dec)

The stability wait added in `06910c36` has not yet had to do anything. Run 52918850478 (#206) printed
`rejected=…frame_dump_mismatch:0` while still running the code from before that change, so the mismatch
did not recur on its own - which means the condition was unstable timing rather than a per-run fault,
and it also means the fix has not been proved by a run. **"Fixed, not yet exercised" is the honest
label until a run either shows the wait settling the screen or shows the 8000 ms cap being reached.**
A fix that never runs is a hypothesis with a commit attached.

## D106. Two instruments answering one question, and the louder one wins (family, recorded 31 Dec, from the baseline cut)

The text reference and the finish-note checks were both judging the note, and neither said which one
owned it. The reference carried `الرد اتقطع` in 7 files before the seed and in 12 after, while
`note_after`, `note_order` and `note_value_scan` asserted the same note per screen. When they
disagreed, the reference won by being the thing the gate reported, and the gate reported it as a text
regression - so the fix we want (changing or removing the note) would have arrived looking like a
regression on the fix.

The same shape appeared three times in one day: the old `finish_note[...]` warning against `note_after`
(two lines, one log, opposite answers), the reference against the note checks, and a green run against
a publish that never happened (`#206`: nothing was missing that was ever expected, so nothing said
anything).

**The rule:** one question, one owner. If two instruments can answer the same question, say in the
file which one owns it and make the other silent about it - a reference answers "did the text change",
the note checks answer "was the note the expected one on the expected screen". Two answers to one
question is not redundancy; it is a decision nobody made, and the loudest instrument decides it by
default.

Fixed in `9744f503`: the gate strips the note from both sides of the comparison and prints how many
tokens it dropped, so the note is invisible to the reference and visible in the log.

## D107. The measurement reports absence when the evidence was lost, never looked for, or the wrong question was asked (class, recorded 31 Dec)

Five instances in one day, none of which looks like the others:

1. **A 77% "answer route failure"** that was Sentry uploads and a double-fetch, because the reject branch
   hardcoded the route label. The number was real; the sentence beside it named a cause nobody had
   measured.
2. **`armed_missing` reporting a lost line as a missing marker.** Run 52933404608 reached the extensions
   screen at 09:09:47, read logcat at 09:10:57, and read again at the end when the ring had wrapped and
   one line was left (`reads=[85 1] buffer_rotated=yes`). `ExtensionsTitle` was listed as a marker that
   never printed. The code at `AssistantExtensionsPage.kt:57` is an `onTextLayout` on the very `Text`
   that drew the title (node `[187,88][304,138]`, text «الإضافات»), with no branch around it, so the
   marker ran and the reading lost it.
3. **A daily archive that verifies bytes while missing four of the ten tables the app reads.** The
   checksum was honest and the coverage was never asked about.
4. **Frames that photograph the empty app six minutes before the seed** and are then read as "the app".
   The picture is real; the state in it is not the state anyone meant.
5. **A GitHub API that says `merged: false` after main already carries the merge commit.** The PR page
   and the API both said open while `branches/main` said `68b5d653 Merge pull request #24`.
6. **A red run whose work was green.** Run 52938607530 reads `failure` at run level while `audit` and
   `gate` are both `success`: the only red job was `audit-arm64`, which could never pass because Google
   ships no Android emulator package for linux-arm64. The same fault with the sign flipped - a verdict
   saying something other than what happened - and the reason a permanently red job is worse than no
   job. Fixed by removing it, not by `continue-on-error`, which would have made a job that cannot pass
   into a green run and told the same lie more quietly.

**The rule:** before a measurement is allowed to say "absent", it has to be able to say how it looked. A
zero that comes from a lost buffer, an unread table, a state that was never reached, a stale API, or a
label chosen before the cause was known is not a zero - it is a question nobody asked. Concretely: read
the evidence at the moment it is produced rather than at two checkpoints later, name the denominator
beside every count, and when a check can only fail one way, prove it can also pass.

Fixed for instance 2 in `ci/emu-audit5.sh`: `reach()` now reads the probe at the moment the screen
appears and appends to the union the report counts, so a line that prints is recorded before the ring
can evict it, and `frames/timing.txt` carries `armed_at[<screen>]` for every visited screen.

## D108 — the app receives the dark-mode press and does not re-theme (two independent boots)

Two runs of the same commit `7587c27e` (run 52942350638, jobs 163918319254 and 163929821025), separate emulator boots:

| measure | attempt 1 (10:07) | retry (10:32) |
|---|---|---|
| `theme-live` light mean_luma | 232.2 | 232.2 |
| `theme-live` dark mean_luma | 239.9 | 239.9 |
| delta | 7.7 | 7.7 |
| `[dark]` chat screen mean_luma | 248.1 | 248.1 |
| press 1 at 70 87 | `changed=no` | `changed=no` |
| press 2, same point | `changed=yes` (wrong, see below) | `changed=yes` (wrong, see below) |

CORRECTION (31 Dec, run 52955415213): the second press did **not** move the tree either. The audit
printed `tapcheck[10]: label='dark again' at 70 87 before= after=d93a3bfa changed=yes` - no before-dump
existed, and the code treated "no before + an after" as a change. The after hash `d93a3bfa` is the same
hash the first press had before and after it, so the screen never moved. The tapcheck bug is D110; the
sentence "the press reaches the app" was built on it and is withdrawn.

What stands: three boots, identical numbers (232.2 / 239.9 / 7.7 / 248.1), and no press that moved the
screen. Two readings are still consistent with that - the app does not re-theme, or the audit cannot
press the right node (the same run's VERDICT warns `1 tap(s) pressed a node that does not contain the
point they were aimed at ... names=[dark again]`). The ref-based press plus the `checked` state before
and after is what separates them.

SECOND CORRECTION (31 Dec, run 52961154164, green): the app re-themes when the press registers.
`dark_selection: presses=1 … selection before=[[188,68][288,116]:true,…] after=[[211,68][288,116]:false,
[133,68][209,116]:false,[32,68][131,116]:true] moved=yes`, `theme-live delta=178.4`, `dark mean_luma=20.4`,
and the published `v1-settings-dark.png` in call-52961154164 is a dark settings page with the dark
segment selected. So the theme follows the selection.

The press in that run was at 70 92, the centre of a RadioButton at (32,68)-(108,116); the presses in the
three failing boots were at 70 87, the centre of the same RadioButton at (32,63)-(108,111). Both were
inside the control, so this is not aim.

What is left of D108 is narrower and worse to prove: the press sometimes does not reach the app at all.
One boot in four registered it and the app behaved correctly. The subject is input delivery, not theme
application, and the evidence does not yet say whether the loss is in the app or in the emulator.

## D110 - a missing before-dump was read as "the screen changed"

`tapcheck` decided `changed=yes` whenever an after-dump existed, even with no before-dump: the branch
`elif [ -n "$after_md5" ]` never looked at `$before_md5`. Run 52955415213 printed `before=` empty and
`changed=yes` on the same line, and that `yes` travelled into the theme verdict as "the press landed
and the tree moved" - a statement about the app built on an absence. Fixed to `changed=unknown` when
there is no before-dump, with the after hash still printed.

## D109 — `reply-slow` failed on a race and named the provider

Run 52942350638's first audit failed `[reply-slow]` with "the slow provider never answered (the
provider endpoint was failing(503))". The answer had already arrived: `ui-reply-wait.xml`, published,
carries «رد متأخر — المزوّد كان بيفكر.» at 10:19:18, eight seconds after the send.

The script took its "new text" baseline from that same frame, three seconds after the press in the
script but about nine in practice (sleep + screencap + dump). The baseline therefore contained the
answer, the 60-second loop could never see new text, and the failure was blamed on a 503.

The retry job of the same run, same code, same 503, passed the check:
`answer[reply-slow]: verdict=answered … text='رد متأخر — المزوّد كان بيفكر.'`.

Rule: a baseline for "did something appear" must come from a frame that cannot contain the thing,
taken before the action that could produce it. Fixed on branch `fix-reply-slow-baseline` (baseline
from `ui-reply-slow-typed.xml`, dumped before the press).

## D111 - a stale comment in the workflow says the patches are inlined (open, text written)

`v1-build.yml` lines 92-93 still read "Nothing in this workflow ever needed them before, because
patch-b/c/e/firebase are inlined as base64 below". They are not: all nineteen patches are read from
`ci/patches/p01.b64` .. `p19.b64`, hashed against `ci/patches/MANIFEST.sha256` (19 entries), and the
step fails on `bad != 0` and on `n == 0` ("no patch file was checked, so this step proved nothing").

Cost of leaving it: it made main and the audit both believe step 1 of the phone plan had not started,
twice. Not zero.

Not fixed on 31 Dec because the file is 137 KB and this repo refuses to replace an existing file, so
the edit is a delete-then-add of the whole workflow for one sentence. Fix it in the next commit that
touches the workflow for a real reason, with this wording:

    # The patches, the four Kotlin replacements and patch-f/patch-g are files in this repo,
    # hashed against ci/patches/MANIFEST.sha256 before any of them is used. Nothing is inlined.
## D112 - `assets/v1-defaults.json` is written into the apk and read by nothing (open, text written)

Found on 31 Dec while building the room-link check, and it made that check wrong on its first run.

The build writes `assets/v1-defaults.json` with the relay host into the apk
(`ci/emu-audit5.sh:relay_host()` reads it as `asset_host`, and run 52996090000's own first check typed
the address from it). **The app never reads that file.** The host the app uses is a constant in
`RoomLink.kt` (`HOST = "relay.thomas0maged.workers.dev"`), so the asset is a second, unreferenced
copy of one fact.

Why it matters beyond tidiness: the first version of `ci/roomlink-audit.sh` took the address from the
asset and typed it into the link page. On a day when the two disagree, that check would pass while the
app talked to another address - a test path that is not the production path, which is worse than no
check at all. The script now reads the app's own constant from `classes*.dex`, prints both, and goes
red (`not_measured reason=the asset and the app disagree on the relay address`) when they differ.

Two ways to close it, and the choice is the parent's:
- delete the writer, so the fact exists once and in the code; or
- keep it and make something read it, so it cannot drift.

Not deleted on 31 Dec: the parent's rule is to report a dead file by name and not remove it.

Cost of leaving it: every reader of the apk now has two places to look for one address, and one of
them is wrong. Not zero.

### Decided 31 Dec - the writer goes, no reader is written, and the guard keeps its place with new content

The parent chose: remove the writer, and do not write a reader. The fact lives once, in `RoomLink.kt`.

But the guard that stood there does not disappear with it. Its job changes from *writing* the address
to *checking* it, because the failure this defect produced was two sources drifting apart unseen. The
replacement block, in the same place in `.github/workflows/v1-build.yml`:

    if [ -z "${BASE_URL:-}" ]; then echo "::error::BASE_URL is empty"; exit 1; fi
    BASE_HOST=$(echo "$BASE_URL" | sed -E 's#https?://([^/]+).*#\1#')
    HOST_IN_CODE=$(grep -oE 'HOST *= *"[^"]+"' ci/patches/roomlink/RoomLink.kt | sed -E 's/.*"([^"]+)".*/\1/')
    echo "BASE_HOST=$BASE_HOST HOST_IN_CODE=${HOST_IN_CODE:-none}"
    if [ -z "$HOST_IN_CODE" ]; then echo "::error::no HOST constant found in RoomLink.kt"; exit 1; fi
    if [ "$BASE_HOST" != "$HOST_IN_CODE" ]; then
      echo "::error::BASE_URL host ($BASE_HOST) and RoomLink.kt HOST ($HOST_IN_CODE) disagree - see D112"
      exit 1
    fi

So `$BASE_URL` keeps a consumer: it is compared, not written. Nothing is `printf`ed into an asset, and a
disagreement fails the build instead of shipping quietly.

Still open at the time of writing: the workflow change is prepared and not yet deployed, and
`ci/roomlink-audit.sh` still fails on a missing asset instead of printing `asset=absent` - the asset
stops existing the moment the writer goes, so the check must say it is absent, not go red over it.
