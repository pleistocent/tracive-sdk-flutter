#!/usr/bin/env bash
# Checks that this commit can be released as X.Y.Z. Run by release.yml, by publish.yml, and by hand
# before a manual release:
#
#   tool/check-release.sh X.Y.Z [release-notes-file]
#
# It does not check whether X.Y.Z is released already: publish.yml has to pass on a rerun, after
# the first of the two packages is out.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() {
  if [ "${GITHUB_ACTIONS:-}" = "true" ]; then echo "::error::$1"; else echo "check-release: $1" >&2; fi
  exit 1
}

VERSION="${1:-}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Invalid version '$VERSION': expected x.y.z with no 'v' prefix"
NOTES="$(mktemp -d)/notes.md"
trap 'rm -rf "$(dirname "$NOTES")"' EXIT

# The example counts: `flutter pub get` in extended/ resolves it too, and by the time that fails in
# publish.yml, tracive_sdk is already out.
for file in pubspec.yaml extended/pubspec.yaml; do
  declared="$(sed -n 's/^version:[[:space:]]*//p' "$file")"
  [ "$declared" = "$VERSION" ] || fail "$file says version $declared, not $VERSION"
done
for file in extended/pubspec.yaml extended/example/pubspec.yaml; do
  constraint="$(sed -n 's/^  tracive_sdk:[[:space:]]*//p' "$file")"
  [ "$constraint" = "^$VERSION" ] || fail "$file asks for tracive_sdk $constraint, not ^$VERSION"
done

# The two changelogs have different heading shapes: `## [x.y.z] — date` and a plain `## x.y.z`.
section() {
  awk -v exact="$2" -v prefix="$3" '
    !inside && ($0 == exact || (prefix != "" && index($0, prefix) == 1)) { inside = 1; next }
    inside && index($0, "## ") == 1 { exit }
    inside { print }
  ' "$1"
}
base="$(section CHANGELOG.md "## [$VERSION]" "## [$VERSION] ")"
extended="$(section extended/CHANGELOG.md "## $VERSION" "")"
[[ "$base" =~ [^[:space:]] ]] || fail "CHANGELOG.md has no '## [$VERSION]' section, or it is empty"
[[ "$extended" =~ [^[:space:]] ]] || fail "extended/CHANGELOG.md has no '## $VERSION' section, or it is empty"
# shellcheck disable=SC2016
printf '```sh\nflutter pub add tracive_sdk tracive_sdk_extended\n```\n\n## tracive_sdk\n\n%s\n\n## tracive_sdk_extended\n\n%s\n' \
  "$base" "$extended" > "$NOTES"

# tracive_sdk_extended is built from these two at the partner's side, so they have to exist first.
pom="https://repo1.maven.org/maven2/com/pleistocent/tracive-sdk-extended-ui/$VERSION/tracive-sdk-extended-ui-$VERSION.pom"
curl -fsSL --retry 3 --max-time 60 -o /dev/null "$pom" \
  || fail "tracive-sdk-extended-ui $VERSION is not on Maven Central. Release the Kotlin SDK first"

zip="https://github.com/pleistocent/tracive-sdk-swift/releases/download/$VERSION/TraciveReportCore.xcframework.zip"
curl -fsSL --retry 3 --max-time 300 -o "$(dirname "$NOTES")/core.zip" "$zip" \
  || fail "The Swift release $VERSION has no TraciveReportCore.xcframework.zip. Release the Swift SDK first"
pinned="$(tr -d '[:space:]' < extended/ios/TraciveReportCore.sha256)"
actual="$(shasum -a 256 "$(dirname "$NOTES")/core.zip" | cut -d' ' -f1)"
[ "$actual" = "$pinned" ] \
  || fail "extended/ios/TraciveReportCore.sha256 pins $pinned, but the Swift release serves $actual"

[ -z "${2:-}" ] || cp "$NOTES" "$2"
echo "check-release: $VERSION is consistent, and its Kotlin and Swift artifacts are out."
