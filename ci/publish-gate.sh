#!/usr/bin/env bash
# The publish guard's three comparisons, as one function, so they can be tested without a run.
#
# Each check compares two numbers that come from different places: what the audit counted, and what
# the guard actually let through. A field that asserts its own correctness cannot fail; a number that
# has to agree with another number can. Run 52319715714 is why this exists: it reported
# verified_states=30 of 32 while the guard dropped the only picture of one of those 32.
#
#   publish_gate <blocked_png> <declared_working> <missing_evidence> <half_pairs> <counted_missing>
#
#   1. blocked_png must equal declared_working: a picture the guard refuses and the audit does not
#      call a working file is a proof the run counts and nobody can open.
#   2. missing_evidence must be 0: every dump the audit named as the evidence behind a number has to
#      survive the guard, or the number rests on a file that is not there.
#   3. half_pairs must be 0: a frame published without its dump is half a piece of evidence.
#   4. counted_missing must be 0: every file the audit declared as counted has to be in the artifact.
#      A counted state whose frame was never written is a number with no evidence, and it is not the
#      same fault as a counted frame the guard refused - that one is named and published instead.
#
# Returns 0 when all three hold, 1 when any fails, and prints which one failed and the numbers.
#
# HOW THIS IS CALLED: the workflow runs this file as a program, with four numbers:
#     bash gate-src/ci/publish-gate.sh <blocked_png> <declared_working> <missing_evidence> <half_pairs>
# and stops the publish job on a non-zero exit.
#
# 28 December 2026: the file defined publish_gate() and then only handled --self-test. Called the
# way the workflow calls it, it defined the function, never called it, and exited 0. Seven green
# self-tests, a correct rule, a correct implementation, and a production path that never judged a
# run - publish #187 went out with blocked_png=2 declared_working=1 through a gate that was not
# there. The self-test below now runs the script through that same invocation, because a test that
# uses a different entry point than the caller tests something the caller never does.
publish_gate() {
  local blocked_png="${1:-}" declared_working="${2:-}" missing_evidence="${3:-}" half_pairs="${4:-}" counted_missing="${5:-}"
  local bad=0
  case "$blocked_png" in ''|*[!0-9]*) echo "gate: blocked_png is not a number: '$blocked_png'"; bad=1 ;; esac
  case "$missing_evidence" in ''|*[!0-9]*) echo "gate: missing_evidence is not a number: '$missing_evidence'"; bad=1 ;; esac
  case "$half_pairs" in ''|*[!0-9]*) echo "gate: half_pairs is not a number: '$half_pairs'"; bad=1 ;; esac
  case "$counted_missing" in ''|*[!0-9]*) echo "gate: counted_missing is not a number: '$counted_missing'"; bad=1 ;; esac
  if [ "$bad" -ne 0 ]; then return 1; fi

  if [ "$declared_working" = "unknown" ]; then
    # No declared count in the summary is not a pass: it means the line this gate compares against was
    # not found, and a gate that passes when its reference is missing is a gate that never fires.
    # Naming the line, not just the symptom: a refusal that says "was not found" leaves the reader to
    # guess which of the summary's lines is missing, and run 53270638332 was refused exactly that way.
    echo "gate: declared_working=unknown - the summary has no 'Not counted here: N working file(s)' line (ci/gate-contract.txt: 'Not counted here: N working file(s)|gate'), so nothing can be compared"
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
  if [ "$counted_missing" -ne 0 ]; then
    echo "gate: FAIL counted without a frame - $counted_missing state(s) the audit counts have no file in the artifact"
    ok=1
  fi
  if [ "$ok" -eq 0 ]; then
    echo "gate: pass blocked_png=$blocked_png declared_working=$declared_working missing_evidence=0 half_pairs=0 counted_missing=0"
  fi
  return "$ok"
}

# Proof that it fails when it should, and passes when it should: a check that only ever passes is a
# signature, not a check. The first case is run 52319715714's own numbers.
if [ "${1:-}" = "--self-test" ]; then
  rc=0
  self="$0"
  # Every case below runs THIS FILE as a program with numbers, which is exactly how the workflow
  # calls it. Calling publish_gate directly would have passed on the broken version too.
  expect_fail() {
    local label="$1"; shift
    if out=$(bash "$self" "$@" 2>&1); then
      echo "self-test: MISSED - $label should have failed (exit 0, output: ${out:-none})"; rc=1
    else
      echo "self-test: ok - $label fails"
    fi
  }
  # Failing is half of it: the refusal must name the line, or the reader is left to search the summary.
  expect_fail_naming() {
    local label="$1" want="$2"; shift 2
    if out=$(bash "$self" "$@" 2>&1); then
      echo "self-test: MISSED - $label should have failed (exit 0, output: ${out:-none})"; rc=1
    elif ! printf '%s' "$out" | grep -qF "$want"; then
      echo "self-test: WRONG - $label failed but the refusal does not name '$want': $out"; rc=1
    else
      echo "self-test: ok - $label fails and names '$want'"
    fi
  }
  expect_pass() {
    local label="$1"; shift
    if out=$(bash "$self" "$@" 2>&1); then
      echo "self-test: ok - $label passes"
    else
      echo "self-test: WRONG - $label should have passed: $out"; rc=1
    fi
  }
  expect_fail "2 dropped pngs, 1 declared working file" 2 1 0 0 0
  expect_fail "a named evidence dump was dropped"        1 1 1 0 0
  expect_fail "a published frame lost its dump"          1 1 0 1 0
  # A refusal has to name the line it could not find. Run 53270638332 was refused with "was not found"
  # and no line named, which sent the reader to the summary to guess.
  expect_fail_naming "the declared count is missing" "Not counted here: N working file(s)" 1 unknown 0 0 0
  expect_fail "a non-numeric count"                      1 x 0 0 0
  # The fourth rule, in both directions: a counted state with no file must stop the publish, and the
  # same numbers with the file present must go through. A rule that has only been seen to pass is a
  # signature, and this one was written the day a counted state's frame was refused by a list.
  expect_fail "a counted state has no file in the artifact" 1 1 0 0 1
  expect_fail "a counted state is missing and a png is undeclared" 2 1 0 0 1
  # No numbers at all is how the script behaved before today: it must fail, not pass.
  expect_fail "called with no numbers at all"
  expect_pass "all three consistent"                     1 1 0 0 0
  expect_pass "nothing dropped at all"                   0 0 0 0 0
  expect_pass "a counted frame is present and published" 1 1 0 0 0
  echo "self-test: every case behaved, rc=$rc (0 = every case as expected)"
  exit "$rc"
fi

# The production path: the workflow's own invocation. Without this branch the file is a library
# that the workflow believes is a program, which is the defect this comment sits next to.
publish_gate "$@"
exit $?
