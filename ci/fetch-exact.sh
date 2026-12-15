#!/usr/bin/env bash
# His exact APK, if this runner can read it.
#
# The file he installed is a release asset on the private repository. A deploy key cannot read
# release assets, so this tries the one token the CI repository already holds and checks the result
# against the hash measured from the six parts that were sent to him. A file that does not match is
# deleted rather than installed: testing a different file and calling it his is the failure this
# whole job exists to avoid.
set +e
# Provided by the workflow through env; empty here means "this runner has no token".
: "${GH_TOKEN:=""}"

WANT="111570afbb7e4f337c0adfa600e4528ea5e655a04674113dba5d6e22c7a65128"
TAG="v1.67.0-112"
ASSET="InstinctPlus-1.67.0-112-fixedkey.apk"

mkdir -p dist
rm -f dist/exact.apk

if [ -z "$GH_TOKEN" ]; then
  echo "EXACT=no-token"
  exit 0
fi

gh release download "$TAG" --repo devthomas077/instinct-plus-native \
  --pattern "$ASSET" --dir dist --clobber > fetch.log 2>&1
if [ ! -f "dist/$ASSET" ]; then
  echo "EXACT=unavailable"
  head -5 fetch.log
  exit 0
fi

GOT=$(sha256sum "dist/$ASSET" | cut -d' ' -f1)
echo "EXACT=sha $GOT size=$(stat -c%s "dist/$ASSET")"
if [ "$GOT" = "$WANT" ]; then
  mv "dist/$ASSET" dist/exact.apk
  echo "EXACT=yes"
else
  echo "EXACT=sha-mismatch wanted=$WANT"
  rm -f "dist/$ASSET"
fi
exit 0
