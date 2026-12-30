#!/usr/bin/env bash
# Asks pub.dev whether it serves a version, waiting up to the given seconds for it to appear:
#
#   tool/pub-has.sh tracive_sdk X.Y.Z [seconds]
#
# Exit 0: served. Exit 1: not served. Exit 2: pub.dev gave no usable answer, which is not a "no".
set -uo pipefail

package="$1" version="$2" deadline=$((SECONDS + ${3:-0}))
while :; do
  # The listing, because it is what `pub get` reads. A retracted version is still in it.
  answer="$(curl -fsSL --retry 3 --max-time 30 "https://pub.dev/api/packages/$package" \
    | jq -r --arg v "$version" 'if (.versions | length) > 0 then any(.versions[]; .version == $v) else "unknown" end')"
  if [ "$answer" = "true" ]; then
    echo "pub.dev serves $package $version"
    exit 0
  fi
  [ "$SECONDS" -lt "$deadline" ] || break
  sleep 15
done
if [ "$answer" = "false" ]; then
  echo "pub.dev does not serve $package $version"
  exit 1
fi
echo "pub.dev did not say whether it serves $package $version" >&2
exit 2
