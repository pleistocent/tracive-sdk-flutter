# Releasing the Flutter packages

`tracive_sdk` and `tracive_sdk_extended` (in `extended/`) share one version and one `vX.Y.Z` tag. A
maintainer of this repository, `admin` or `maintain`, can release them.

`tracive_sdk_extended` pulls an Android library from the Kotlin SDK and an XCFramework from the Swift
SDK, both at its own version. So the order for a version is **Kotlin, Swift, then this repository**.

## 1. Prepare the release commit

- `version:` in `pubspec.yaml` and `extended/pubspec.yaml`.
- `tracive_sdk: ^X.Y.Z` in `extended/pubspec.yaml` and `extended/example/pubspec.yaml`.
- `CHANGELOG.md`: move the entries out of `## [Unreleased]` into `## [X.Y.Z] — YYYY-MM-DD`, and add
  the link at the bottom.
- `extended/CHANGELOG.md`: a plain `## X.Y.Z` heading. A package with no changes still gets an entry
  saying the version moved with the other one.
- `extended/ios/TraciveReportCore.sha256`: the SHA-256 of the Swift release's
  `TraciveReportCore.xcframework.zip`.
- `extended/tool/sync-swift-sources.sh --check`, with the Swift SDK checked out beside this
  repository at its release commit. No workflow runs it.

`tool/check-release.sh X.Y.Z` checks all of that except the last line, and that the Kotlin and Swift
artifacts are out. The workflows run it too.

## 2. Run the Release workflow

**Actions → Release → Run workflow**, with `version` = `X.Y.Z`. `dry_run` runs every check and stops.

| Stage | What it does |
| --- | --- |
| `authorize` | The dispatcher is `admin` or `maintain`, and a real release runs from `main` |
| `preflight` | `tool/check-release.sh`, and no tag or pub.dev version exists yet for either package |
| `verify` | The full `ci.yml` gate set |
| `package-check` | `flutter pub publish --dry-run` for both packages |
| `tag` | Depends on the setup, see below |

| `PUB_AUTOMATED_PUBLISHING` | `RELEASE_PAT` | What `tag` does |
| --- | --- | --- |
| not `true` | either | Nothing is tagged. The summary prints [Release by hand](#release-by-hand) |
| `true` | absent | Prints the commands to push the tag. That push starts **Publish** |
| `true` | present | Pushes the tag, which starts **Publish** |

**Publish** releases `tracive_sdk`, waits until pub.dev serves it, releases `tracive_sdk_extended`,
then creates the GitHub release.

## Release by hand

This is the procedure until automated publishing is set up. Use the pinned Flutter, 3.29.3, and a
clean checkout of the release commit.

```bash
# 1. Tag
V=X.Y.Z
tool/check-release.sh $V && test -z "$(git status --porcelain)" &&
  git tag -a v$V -m "tracive_sdk and tracive_sdk_extended $V" && git push origin v$V

# 2. tracive_sdk. Answer y.
flutter pub publish
tool/pub-has.sh tracive_sdk $V 900

# 3. tracive_sdk_extended, only after the line above says pub.dev serves tracive_sdk. Answer y.
cd extended
rm -rf ios/Frameworks pubspec_overrides.yaml example/pubspec_overrides.yaml
flutter pub get
GIT_CEILING_DIRECTORIES="$(dirname "$PWD")" flutter pub publish
cd ..

# 4. The GitHub release
tool/pub-has.sh tracive_sdk_extended $V 900
tool/check-release.sh $V /tmp/notes.md
gh release create v$V --title $V --notes-file /tmp/notes.md --verify-tag
```

`GIT_CEILING_DIRECTORIES` is needed because the root `.pubignore` lists `/extended/`: without it pub
stops with "The pubspec is hidden". It also turns off pub's check for uncommitted changes, which is
why step 1 checks for a clean tree. `ios/Frameworks` holds a downloaded XCFramework of about 18 MB
that must not ship.

## Set up automated publishing

In this order:

1. **pub.dev, once per package**: `tracive_sdk` and `tracive_sdk_extended` → **Admin** → **Automated
   publishing** → enable publishing from GitHub Actions, with repository
   `pleistocent/tracive-sdk-flutter`, tag pattern `v{{version}}` and `push` events. pub.dev's guide
   suggests a pattern per package; the same one on both is what lets one tag release both.
2. **GitHub**: the repository variable `PUB_AUTOMATED_PUBLISHING` = `true`. From then on every
   `vX.Y.Z` tag push publishes, so stop publishing by hand.
3. **Optional**: a `RELEASE_PAT` secret, a fine-grained token with **Contents: read and write** on
   this repository only. A tag pushed with `GITHUB_TOKEN` starts no workflow, so without it a
   maintainer pushes the tag.

No pub.dev credential is stored. Publishing uses the OIDC token GitHub mints for the run, which
pub.dev accepts only for the configured repository and a tag matching the version.

A `v*` tag ruleset limited to maintainers is worth adding: the workflow's own maintainer check can be
edited in the commit that gets tagged.

## When something goes half-wrong

**A gate failed in Release.** Nothing was tagged. Fix it and run it again with the same version.

**Publish stopped partway.** Open the run and choose **Re-run all jobs**. It skips whatever is on
pub.dev already and finishes the rest. Do this rather than re-pushing the tag. If it still fails, or
there is no run, finish by hand from the first step that is missing: step 3 when only `tracive_sdk`
is out, step 4 when both are. `tool/pub-has.sh <package> X.Y.Z` says which are out.

**The fix needs a new commit.** When neither package is out, delete the tag
(`git push --delete origin vX.Y.Z`), commit, and start again with the same version. When
`tracive_sdk` is out, never move the tag: release the next patch version of both.

**A broken version reached pub.dev.** Retract it within 7 days, on the package's Admin tab. That stops
new resolutions from picking it; it does not remove it. Then ship a patch.
