# I+ native — state

## Merge criterion (set 31 Dec 2026)

`merge_criterion=relay_503_only until 2027-01-07`

- A run on this lane may be merged while it is **red on `reply-slow` alone**, and only when its own
  summary prints **`only_failure=relay_503`**. That line is printed only when the whole run names
  exactly one failure, that failure is the slow reply, **and** the app's own log carried a 5xx or the
  store's error on the chat path (`frames/chat-path.txt` is not empty).
- **Any second failure makes `only_failure=none`** and there is no merge. The exception covers a named
  external outage; it does not cover a missing piece of evidence.
- **From 2027-01-07 the criterion goes back to green, by itself.** An exception without an end date is
  a permanent permission, so the date is part of the rule and not a note beside it.
- Why the date: the relay's store is unreadable until then (Supabase egress quota), so `/v1/models`
  answers 503 and the slow-reply test cannot pass. Nothing in this repo can change that.

## What the exception rests on

- The evidence is the **chat path itself**: when the slow reply fails, the audit reads the app's own log
  and keeps the lines that carry a 5xx or the store's own error in `frames/chat-path.txt`. That file is
  the basis, and it is published with the frames.
- The `/v1/models` probe is printed on the same line as **context, never as the basis**. `ci/emu-audit5.sh`
  has said since run #172 that a 5xx on that path is not proof about the path the app uses, and an
  exception built on it would be an exception built on the wrong endpoint.
- **If the chat-path file is empty there is no exception**, even when the probe answers 503. A red with
  `only_failure=none` means the run could not show that the relay was the cause, and that is a run to
  read, not a run to merge.

## What the criterion does not say

- It does not excuse any other red, including a crash, a missing frame, or a check that could not run.
