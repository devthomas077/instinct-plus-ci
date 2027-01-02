# baseline.md - the routes this build actually carries

Recorded from runs, not from the source. A route is written here only when a run saw it open the screen it
names, and the run is named beside it. When a route stops working that is a change in the app: the audit
tries the next one and prints which one worked (`MODELS_ROUTE`), and it never reports a missing row as an
app failure.

## The providers screen (المزوّدون)

| build | route | evidence |
| --- | --- | --- |
| up to run 53341082498 (v67, `93cb59fd`) | settings -> row `تكوين` | the audit stood on the settings page and the row was there |
| run 53347983478 (v69, `846c96e7`) | `تكوين` is **gone** from the settings page | that run's settings dump carries 14 texts and none of them is `تكوين`; the failure line names the screen it was standing on: `الإشعارات | الإعدادات العامة | وضع الألوان | النظام | فاتح | داكن | التفضيلات` |
| from run 53347983478 on | tried in order: `تكوين` -> drawer row `إعداد مساعدين مخصصين (وكلاء)` -> quick-start `إعداد مزوّد` | the drawer carries the second and the quick-start screen carries the third, both in that run's own dumps |

The audit prints `MODELS_ROUTE result=<route> tried=[...]`. When none of the three opens `المزوّدون` it stops
with `BARRIER=models_route_missing` and the models checks are `NOT_REACHED`, not `FAIL`: the app never promised
this audit a particular row.

## The settings page (الإعدادات)

Proved by two rows together, never by one word: `الإضافات` **and** (`الإشعارات` or `التفضيلات`). Every screen in
this app carries a row called `الإعدادات`, so that word on its own proves nothing. The predicate is
`on_settings_file <dump>`; the prefs return path, the prefs gate and the models gate all call it, so they cannot
disagree about which screen is in front.

## The drawer

Opened by the row `قائمة المحادثات`. It carries `إعداد مساعدين مخصصين (وكلاء)`, `الإحصائيات`, `الإعدادات`,
`البحث في الرسائل`, `إنشاء الوسائط`.

## The eight rows at the bottom of settings

`حول`, `البدء السريع`, `التوثيق`, `تبرع`, `Discord`, `QQ`, `إدارة التخزين`, `الترحيل من DeepSeek`.
Two of them (`تبرع`, `QQ`) are design items and are counted apart from coverage: opening them proves the row
exists, not that the app covers a screen a user needs.
