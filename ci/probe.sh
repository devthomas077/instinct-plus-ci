#!/usr/bin/env bash
# Break one thing on purpose, then ask the walk that guards it to go red.
#
# A walk that has only ever been green cannot be read: there is no telling whether it is watching
# the app or just passing. This applies one deliberate defect to the tree, builds it, runs that one
# walk, and passes only when the walk FAILS and names the broken thing.
#
#   ci/probe.sh <probe> "<TestClass#method ...>"
set -euo pipefail
NAME=${1:?probe name}
shift
METHODS=${*:?at least one test method}

python3 "ci/probes/${NAME}.py"
echo "--- the tree now carries the defect; building it"
gradle -PrelayStoreFile="$RUNNER_TEMP/ci.jks" -PrelayStorePassword=cipass -PciTestBuild=release \
  -PbridgeToken="${BRIDGE_TOKEN:-}" \
  assembleRelease assembleReleaseAndroidTest --console=plain

echo "--- running the walk that is supposed to catch it"
set +e
bash ci/walks.sh "probe-${NAME}" "$METHODS"
WALK_STATUS=$?
set -e

if [ "$WALK_STATUS" -eq 0 ]; then
  echo "::error::BLIND WALK: the $NAME walk stayed green with the defect in place"
  exit 1
fi
echo "RED as it should be: the $NAME walk caught the defect"
# The evidence is the walk's own log and frames, uploaded by the workflow either way.
exit 0
