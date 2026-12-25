# I+ native — backlog

## B1. The app must show which model actually answered (recorded 24 Dec, not started)
- The app shows the model it asked for. The swap happens in the relay, not the app: the app retries
  the same provider once and never changes it.
- Needs: the relay returns the model that actually answered, and the app shows it on the message.
- Status: recorded only. Main said: do not work on it now; the relay side is still in progress.

## B2. Models catalogue (opened 25 Dec 03:50 — approved, IN PROGRESS, nothing built yet)
Every row says the name, the category **as a meaning**, and what the size means for the reader
(fast / balanced / heavy). No gigabytes on screen.
- Data already exists: `Provider.kt:18 listModels()`, implemented by OpenAI/Claude/Google/Grok and
  already called from `SettingProviderDetailPage.kt:492` (`ModelList`). No new data layer.
- `SettingModelPage` is a chooser (chat/fast/memory/translate/OCR), not a catalogue.
- Categories by rules on the model id: fast = flash/lite/mini/turbo · balanced = default ·
  deep = reasoning/r1/o3/thinking · vision = vision/vl/multimodal · code = code/coder · free = `:free`.
- **An unknown model goes to a category called "أخرى", with the real name and id and NO adjective.
  "I do not know" is allowed on screen; "balanced" when we do not know is not.**
- If the list fails: "could not get the list", never zero rows.
- The page reads the gateway with a room token that must never enter CI, so it cannot be photographed
  as-is. The audit provider answers `/v1/models` with a fake list instead; that file only exists in a
  ui_audit build, so it cannot work in a delivery build at all.
- Both directions must be photographed: the list arriving, and the list failing.

## B3. A test step must run AFTER the Build step (found 25 Dec 04:20, fixed same hour)
- The Build step is what removes the upstream Google Services plugin from `app/build.gradle.kts`.
  Any `:app:test*` task before it dies on
  `:app:processGithubDebugGoogleServices FAILED - File google-services.json is missing`
  and never reaches a single test.
- The catalogue test was written before the Build step and carried `continue-on-error: true`, so run
  #63 was **green with a failing step in it** and its "success" was reported as proof. It was not.
- Rule: a test step in this workflow belongs after the Build step and before the emulator, and it
  carries no `continue-on-error`. A test that can fail while the run stays green is not a test.
- Both `SupportsToolsTest` and `ModelCategoryTest` now run there. Run #65 is the first run where
  either of them can actually run at all.

## B4. The emulator on ubuntu-latest is flaky, and that makes the proof flaky (25 Dec 04:44)
- Runs 57-62 are the v1-build runs that had an `audit` job. **4 succeeded, 2 failed: 4 of 6.**
- The two failures, **#61 and #62, ran the same tree** (`4d4ff654`) as the green #60, in ~467s and
  ~475s. Nothing in the x86_64 path changed between them: that commit added 64 lines to the
  workflow for arm64 and removed none.
- Both failed on `[reply-hang] the screen did not change from the one before it` - a stability
  frame compared against the frame it is supposed to match. Fixed by giving the script a
  stability-frame mode (commit `9298f50b2a`): a frame that says "the same screen, later" is
  compared for sameness on the dump, with the status bar left out.
- **arm64: two attempts, not one.** #61 was an audit run, not a plain build as an earlier note
  said. Both died in 18s at `Configure emulator` -> `Terminate Emulator` with zero frames.
  Verdict: **not proven on arm64, needs the phone.**
- Decision (main, 04:44): one retry for the x86_64 audit and emulator jobs, recorded in the job
  name, the artifact name and the step summary; arm64 keeps one attempt; two failures close it.
- **Still open:** 4 of 6 is not a rate anyone can call proof. If the audit job fails this often,
  every green is a coin that happened to land, and the number has to be reported with the pass.

## B5. Audit-only code is only compiled by an audit run, so its errors hide until the expensive run (25 Dec 05:14)
- Three times now a Kotlin error in `ui_audit` code has been found by a full audit run, not by a
  build: `#55` (a missing `import R`, an unresolved `collect` receiver) and `#67`
  (`AuditRelay.kt:44:22 Unresolved reference 'rem' for operator '%' on receiver of type 'Unit'` -
  `synchronized(this) { modelCalls += 1 }` returns Unit, and `Unit % 2` is not a number).
- The reason is structural: the audit block and `AuditRelay.kt` are written into the tree only when
  `ui_audit=true`, so a delivery build cannot see them at all. That is deliberate for the delivery
  APK (nothing to bypass), but it means the audit tree is compiled for the first time in the run
  that costs twenty minutes.
- Proposal (not done): the normal build adds one step that compiles the audit variant of the app
  module - `./gradlew :app:compileGithubDebugKotlin` on a tree with the audit patch applied - so an
  error in audit-only code shows up in the cheap build instead of the expensive one. The delivery
  APK is untouched; it is a second, throwaway compilation.
