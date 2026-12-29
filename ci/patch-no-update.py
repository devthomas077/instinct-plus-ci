"""Remove the upstream update announcement from the vendored app.

Run #174 went red because the app drew an "update available 3.5.0" dialog over its own drawer: the
settings row was covered, so every settings state after it failed - 48 errors, reproduced on the retry
with the same dump md5. The dialog's changelog is Chinese, and the version it advertises belongs to
the upstream app, not to this build.

Thomas's rule is that Chinese text that shows up as an announcement is removed, not translated. The
announcement's source is the checker, so this removes the source: the state the UI reads can only ever
be Loading, and because nothing collects updateState any more the checker never starts, so no request
leaves the device. Removing the request and not only the card matters - a checker that still asks and
stays silent comes back the day the endpoint answers differently.

Usage: python3 patch-no-update.py <path to .../me/rerere/rikkahub>
"""

import pathlib
import sys

root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "app/src/main/java/me/rerere/rikkahub")
checker = root / "utils" / "UpdateChecker.kt"
if not checker.exists():
    print(f"::error::patch-no-update: {checker} is not there, so the update check was not removed")
    sys.exit(1)

text = checker.read_text(encoding="utf-8")

old_doc = """    /**
     * 要展示给用户的更新状态：Play 版、设置还没加载完、用户暂时关闭了更新提醒时都不检查，保持 Loading。
     */
"""
if old_doc not in text:
    print("::error::patch-no-update: the KDoc above visibleUpdateState is not in the shape this patch was written against")
    sys.exit(1)
text = text.replace(old_doc, "", 1)

old = """    fun visibleUpdateState(settings: Flow<Settings>): Flow<UiState<UpdateInfo>> = settings
        .map { settings ->
            !BuildConfig.IS_PLAY_STORE &&
                !settings.init &&
                settings.displaySetting.updateCheckDisabledUntilEpochMillis <= System.currentTimeMillis()
        }
        .distinctUntilChanged()
        .flatMapLatest { enabled ->
            if (enabled) updateState else flowOf(UiState.Loading)
        }"""

new = """    // No update is ever announced in this build. The state the UI reads stays Loading, and because
    // nothing collects updateState any more the checker never starts, so no request leaves the device.
    // The upstream checker drew an "update available" dialog with a Chinese changelog over this app's
    // own drawer (run #174), and the version it advertises is the upstream app's, not this build's.
    fun visibleUpdateState(settings: Flow<Settings>): Flow<UiState<UpdateInfo>> =
        settings.flatMapLatest { flowOf(UiState.Loading) }"""

if old not in text:
    print("::error::patch-no-update: visibleUpdateState is not in the shape this patch was written against")
    sys.exit(1)

text = text.replace(old, new, 1)
checker.write_text(text, encoding="utf-8")
print(f"patch-no-update: {checker} no longer announces an upstream update")
