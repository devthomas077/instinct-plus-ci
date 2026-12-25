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
