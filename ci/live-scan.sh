#!/usr/bin/env bash
# What the room holds right now, read only.
#
# The harness writes test lines into the room it is given, and "فحص ..." rows are how those lines are
# told apart from his own. This prints them with their ids, direction and the first 40 characters,
# plus the room's total, so a run can be compared with the run before it: a count that moves during a
# run is the harness still writing into the live thread, and a count that does not move is the fix
# holding. It sends nothing and it never prints the token.
set -euo pipefail

if [ -z "${WALK_TOKEN:-}" ]; then
  echo "::notice::LIVE scan=skipped reason=no-token"
  exit 0
fi

B="https://relay.thomas0maged.workers.dev/r/${WALK_TOKEN}"
# The walk build is handed the room's thread name and sends `thread=<name>`; api/messages without
# that name answers for the room's own thread, which is a different list. A scan that leaves it out
# counts rows the harness never wrote and reports harness_flagged=0 on every run no matter what the
# worker stores (13 Dec: marked=4 and harness_flagged=0 with the flag landing on the server).
q=""
if [ -n "${WALK_THREAD:-}" ]; then
  q="?thread=$(printf %s "${WALK_THREAD}" | jq -sRr @uri)"
fi
out=$(mktemp)
# Fifteen jobs start in the same second with the same token, so they arrive together: a short
# jittered wait and three retries keep our own burst from being read as the app being broken.
sleep $((RANDOM % 8))
# The status code, not `-f`: a wrong path, a bad token, a rate limit, a server error and a timeout
# all collapsed into one word before this, so a failed scan and a throttled one looked the same.
code=$(curl -s -m 30 --retry 3 --retry-delay 2 --retry-all-errors \
  -A "InstinctPlus-scan/1" "${B}/api/messages${q}" -o "$out" -w '%{http_code}' || true)
if [ "${code:-000}" != "200" ]; then
  echo "::notice::LIVE scan=failed http=${code:-000} bytes=$(wc -c < "$out" 2>/dev/null || echo 0)"
  exit 0
fi

# Newest first, and the window is passed in: a row is "this run's" when its timestamp is after the
# job started, and the inbound count is the number that says a reply came back.
since=$(date -u -d '90 minutes ago' +%Y-%m-%dT%H:%M:%S 2>/dev/null || echo "1970-01-01T00:00:00")
jq -r --arg since "$since" -f "$(dirname "$0")/live-scan.jq" "$out" \
  || echo "::notice::LIVE scan=failed reason=parse"

# api/ui is the call that drops: 214 fell back, 215 answered, 216 fell back, and run 210 saw it
# answer once and fail once inside the same run while the send path was green every time. Three
# timed calls say what it throws and after how long, which a single status word cannot (main, 13 Dec).
for i in 1 2 3; do
  curl -s -o /dev/null -m 30 -w '::notice::UI-CALL http=%{http_code} s=%{time_total}\n' "${B}/api/ui" || true
done

# The document the app's chrome comes from, as this room answers it. A row that is in his room's
# document and not in the walk room's is invisible to every walk, and without this line the only
# symptom is a test saying "the row is not in the sheet" with nothing to say why (13 Dec).
ui=$(mktemp)
uicode=$(curl -s -m 30 --retry 2 --retry-all-errors -A "InstinctPlus-scan/1" \
  "${B}/api/ui" -o "$ui" -w '%{http_code}' || true)
if [ "${uicode:-000}" = "200" ]; then
  jq -r '"::notice::UI version=\(.version // "absent") more_buttons=\((.data.more_buttons // []) | join(",")) labels=\((.data | to_entries | map(select(.key | startswith("more_label_"))) | map(.key) | join(",")))"' "$ui" \
    || echo "::notice::UI scan=failed reason=parse"
else
  echo "::notice::UI scan=failed http=${uicode:-000}"
fi
rm -f "$ui"
rm -f "$out"
