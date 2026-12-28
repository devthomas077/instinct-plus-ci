#!/usr/bin/env bash
# The publish guard's three comparisons, as one function, so they can be tested without a run.
#
# Each check compares two numbers that come from different places: what the audit counted, and what
# the guard actually let through. A field that asserts its own correctness cannot fail; a number that
# has to agree with another number can. Run 52319715714 is why this exists: it reported
# verified_states=30 of 32 while the guard dropped the only picture of one of those 32.
#
#   publish_gate <blocked_png> <declared_working> <missing_evidence> <half_pairs>
#
#   1. blocked_png must equal declared_working: a picture the guard refuses and the audit does not
#      call a working file is a proof the run counts and nobody can open.
#   2. missing_evidence must be 0: every dump the audit named as the evidence behind a number has to
#      survive the guard, or the number rests on a file that is not there.
#   3. half_pairs must be 0: a frame published without its dump is half a piece of evidence.
#
# Returns 0 when all three hold, 1 when any fails, and prints which one failed and the numbers.
publish_gate() {
  local blocked_png="${1:-}" declared_working="${2:-}" missing_evidence="${3:-}" half_pairs="${4:-}"
  local bad=0
  case "$blocked_png" in ''|*[!0-9]*) echo "gate: blocked_png is not a number: '$blocked_png'"; bad=1 ;; esac
  case "$missing_evidence" in ''|*[!0-9]*) echo "gate: missing_evidence is not a number: '$missing_evidence'"; bad=1 ;; esac
  case "$half_pairs" in ''|*[!0-9]*) echo "gate: half_pairs is not a number: '$half_pairs'"; bad=1 ;; esac
  if [ "$bad" -ne 0 ]; then return 1; fi

  if [ "$declared_working" = "unknown" ]; then
    # No declared count in the summary is not a pass: it means the line this gate compares against was
    # not found, and a gate that passes when its reference is missing is a gate that never fires.
    echo "gate: declared_working=unknown - the audit's 'Not counted here: N working file(s)' line was not found, so nothing can be compared"
    return 1
  fi
  case "$declared_working" in ''|*[!0-9]*) echo "gate: declared_working is not a number: '$declared_working'"; return 1 ;; esac

  local ok=0
  if [ "$blocked_png" -ne "$declared_working" ]; then
    echo "gate: FAIL undeclared unpublished frame(s) - blocked_png=$blocked_png declared_working=$declared_working"
    ok=1
  fi
  if [ "$missing_evidence" -ne 0 ]; then
    echo "gate: FAIL evidence - $missing_evidence named dump(s) did not survive the guard"
    ok=1
  fi
  if [ "$half_pairs" -ne 0 ]; then
    echo "gate: FAIL half pairs - $half_pairs dump(s) refused while their frame was published"
    ok=1
  fi
  if [ "$ok" -eq 0 ]; then
    echo "gate: pass blocked_png=$blocked_png declared_working=$declared_working missing_evidence=0 half_pairs=0"
  fi
  return "$ok"
}

# Proof that it fails when it should, and passes when it should: a check that only ever passes is a
# signature, not a check. The first case is run 52319715714's own numbers.
if [ "${1:-}" = "--self-test" ]; then
  rc=0
  expect_fail() {
    if publish_gate "$2" "$3" "$4" "$5"; then
      echo "self-test: MISSED - $1 should have failed"; rc=1
    else
      echo "self-test: ok - $1 fails"
    fi
  }
  expect_pass() {
    if publish_gate "$2" "$3" "$4" "$5"; then
      echo "self-test: ok - $1 passes"
    else
      echo "self-test: WRONG - $1 should have passed"; rc=1
    fi
  }
  expect_fail "2 dropped pngs, 1 declared working file" 2 1 0 0
  expect_fail "a named evidence dump was dropped"        1 1 1 0
  expect_fail "a published frame lost its dump"          1 1 0 1
  expect_fail "the declared count is missing"            1 unknown 0 0
  expect_fail "a non-numeric count"                      1 x 0 0
  expect_pass "all three consistent"                     1 1 0 0
  expect_pass "nothing dropped at all"                   0 0 0 0
  exit "$rc"
fi
