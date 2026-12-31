# I+ native — state

## Merge criterion (set 31 Dec 2026)

`merge_criterion=relay_503_only until 2027-01-07`

- A run on this lane may be merged while it is **red on `reply-slow` alone**, and only when its own
  summary prints **`only_failure=relay_503`**. That line is printed only when the whole run names
  exactly one failure and that failure is the slow reply with the relay answering 503 at that moment.
- **Any second failure makes `only_failure=none`** and there is no merge. The exception covers a named
  external outage; it does not cover a missing piece of evidence.
- **From 2027-01-07 the criterion goes back to green, by itself.** An exception without an end date is
  a permanent permission, so the date is part of the rule and not a note beside it.
- Why the date: the relay's store is unreadable until then (Supabase egress quota), so `/v1/models`
  answers 503 and the slow-reply test cannot pass. Nothing in this repo can change that.

## What the criterion does not say

- It does not say the relay caused the slow reply. The probe is `/v1/models`; `ci/emu-audit5.sh` states
  in its own comments (from run #172) that a 5xx on that path is **not** proof about the chat path the
  app uses. `only_failure=relay_503` names what was seen, not what caused it.
- It does not excuse any other red, including a crash, a missing frame, or a check that could not run.
