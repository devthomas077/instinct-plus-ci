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
