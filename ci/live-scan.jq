# What the walk room holds right now, read from the page api/messages returns.
#
# Two counters for the same thing on purpose. `harness_prefix` is what identifies harness rows today;
# `harness_flagged` is the `meta.harness` boolean the worker starts writing when it lands. Printing
# both means the day the flag arrives is a transition (one falls as the other rises) instead of a
# disappearance that reads like the harness stopped writing.
#
# `page` is the size of the page this call asked for, not the room. `room_total` is whatever total the
# payload carries, and `absent` when it carries none: a page length was read as a census once tonight
# and it will not be again.
#
# Rows are newest first. The oldest ten were being printed, which is why a scan of a live pass looked
# like it was showing yesterday.
(.messages // []) as $m
| [$m[] | select((.body // "") | startswith("فحص"))] as $prefix
| [$m[] | select((.meta.harness // false) == true)] as $flag
| [$m[] | select(.direction == "in") | select((.created_at // "") > $since)] as $in
| "::notice::LIVE page=\($m | length) room_total=\(.total // .count // "absent") harness_prefix=\($prefix | length) harness_flagged=\($flag | length) in_since=\($in | length)",
  ($prefix | sort_by(.created_at) | reverse | .[0:10][]
    | "::notice::LIVE row id=\(.id) dir=\(.direction) at=\(.created_at) body=\((.body // "")[0:40])")
