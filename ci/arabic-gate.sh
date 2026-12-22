#!/usr/bin/env bash
# The Arabic-text gate.
#
# The app draws in two languages, so every drawn string comes in a pair. A literal that sits in the
# drawing call itself is a string that cannot follow the language: the lock screen showed Arabic
# words in an English layout (run 50936556571, PIN-DIR lang=en) because `PinScreen` had seven of
# them. The fix is not to translate them by hand one at a time - it is to make the count visible
# and let it fall, one file per commit, until it is zero.
#
# What counts: a line that draws (`Text(`, `text =`, `label =`, `note =`, `placeholder =`,
# `title =`, `contentDescription`) and carries Arabic, with no language branch on that line or in
# the four lines above it (`lang ==`, `if (ar)`, `when (ar)`, `ar ->`, `val ar =`, `if (rtl)`).
# A line inside such a branch is correct: that is the pair being chosen.
#
# The budget is a ratchet: a file may never go above its number, and the number only goes down.
set -e
ROOT="${1:-app/src/main/java/com/thomas0maged/relay}"
BUDGET="${2:-ci/arabic-budget.txt}"

[ -d "$ROOT" ] || { echo "::error::arabic-gate: no tree at $ROOT"; exit 1; }

count_file() {
  LC_ALL=C awk '
    /[\330-\333]/ {
      line = $0
      draw = (line ~ /Text\(/ || line ~ /text =/ || line ~ /label =/ || line ~ /note =/ || \
              line ~ /placeholder =/ || line ~ /title =/ || line ~ /contentDescription/)
      guard = (line ~ /lang ==/ || line ~ /if \(ar\)/ || line ~ /when \(ar\)/ || line ~ /ar ->/ || \
               line ~ /val ar =/ || line ~ /if \(rtl\)/)
      if (!guard) {
        for (i = 1; i <= n; i++) if (buf[i] ~ /lang ==/ || buf[i] ~ /if \(ar\)/ || buf[i] ~ /when \(ar\)/ || buf[i] ~ /ar ->/ || buf[i] ~ /val ar =/ || buf[i] ~ /if \(rtl\)/) guard = 1
      }
      if (draw && !guard) c++
    }
    { for (i = 5; i > 1; i--) buf[i] = buf[i-1]; buf[1] = $0; if (n < 5) n++ }
    END { print c + 0 }
  ' "$1"
}

tmp=$(mktemp)
find "$ROOT/ui" "$ROOT/design" -name '*.kt' 2>/dev/null | sort | while read -r f; do
  case "$f" in */ui/Strings.kt) continue ;; esac
  rel=${f#"$ROOT"/}
  n=$(count_file "$f")
  printf '%s %s\n' "$n" "$rel" >> "$tmp"
done

total=$(awk '{s += $1} END {print s + 0}' "$tmp")
echo "ARABIC-GATE total=$total files=$(awk '$1 > 0' "$tmp" | wc -l)"

fail=0
while read -r max rel; do
  case "$max" in ''|'#'*) continue ;; esac
  [ -n "$rel" ] || continue
  now=$(awk -v r="$rel" '$2 == r {print $1}' "$tmp")
  now=${now:-0}
  if [ "$now" -gt "$max" ]; then
    echo "::error::arabic-gate: $rel has $now drawn Arabic literals, budget is $max. Move them to Strings.kt, do not add more."
    fail=1
  elif [ "$now" -lt "$max" ]; then
    echo "ARABIC-GATE $rel $now < $max (lower the budget to $now in ci/arabic-budget.txt)"
  fi
done < "$BUDGET"

while read -r rel n; do
  grep -q " $rel\$" "$BUDGET" || {
    echo "::error::arabic-gate: $rel is not in ci/arabic-budget.txt and has $n drawn Arabic literals"
    fail=1
  }
done <<EOF
$(awk '$1 > 0 {print $2, $1}' "$tmp")
EOF

rm -f "$tmp"
[ "$fail" = 0 ] || exit 1
echo "ARABIC-GATE ok"
