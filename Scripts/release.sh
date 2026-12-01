#!/usr/bin/env bash
# Builds the app from a clean checkout of main and publishes it as a pre-release.
# Usage: Scripts/release.sh <version>      DRY_RUN=1 builds and checks, but pushes and publishes nothing.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
VERSION=${1:?usage: Scripts/release.sh <version>}
TAG="v$VERSION"
REPO=aakpro/MacAudioRecorder
ZIP="MacAudioRecorder-$TAG.zip"
NOTES="ReleaseNotes/$TAG.md"
DRY_RUN=${DRY_RUN:-0}
die() { echo "release: $*" >&2; exit 1; }

[ -s "$NOTES" ] || die "missing $NOTES"
git diff --quiet HEAD -- || die "uncommitted changes"
TITLE="$TAG - $(head -1 "$NOTES" | sed -E 's/^#+ *//')"
if [ "$DRY_RUN" = 0 ]; then
    [ "$(git branch --show-current)" = main ] || die "not on main"
    git fetch -q origin main --tags
    [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || die "main is not in sync with origin"
    git rev-parse -q --verify "refs/tags/$TAG" > /dev/null && die "$TAG already exists"
fi

# 1. Build from a clean checkout, so untracked files can never end up in the binary.
WORK=$(mktemp -d)
trap 'git worktree remove --force "$WORK/src" > /dev/null 2>&1 || true; rm -rf "$WORK"' EXIT
git worktree add -q --detach "$WORK/src" HEAD
(cd "$WORK/src" && Scripts/bundle_app.sh > "$WORK/bundle.log" 2>&1) || { tail -5 "$WORK/bundle.log"; die "build failed"; }
APP="$WORK/src/build/InternalSoundRecorder.app"
Scripts/verify_app.sh "$APP" "$VERSION" || die "the built app failed its checks"
ditto -c -k --norsrc --noextattr --noqtn --keepParent "$APP" "$WORK/$ZIP"
SHA=$(shasum -a 256 "$WORK/$ZIP" | cut -d' ' -f1)
if [ "$DRY_RUN" != 0 ]; then
    echo "dry run ok: $TITLE"
    echo "  $ZIP $(stat -f %z "$WORK/$ZIP") bytes, sha256 $SHA"
    exit 0
fi

# 2. Tag and draft. Nothing is public yet.
git tag -a "$TAG" -m "$TAG"
git push -q origin "$TAG"
gh release create "$TAG" -R "$REPO" --draft --prerelease --verify-tag --title "$TITLE" --notes-file <(tail -n +2 "$NOTES"; printf '\n\n`%s` SHA-256: `%s`\n' "$ZIP" "$SHA") > /dev/null

# 3. Upload the binary, download it again, and check what users would get.
gh release upload "$TAG" "$WORK/$ZIP" -R "$REPO"
mkdir "$WORK/back"
gh release download "$TAG" -R "$REPO" -p "$ZIP" -D "$WORK/back"
[ "$(shasum -a 256 "$WORK/back/$ZIP" | cut -d' ' -f1)" = "$SHA" ] || die "the uploaded zip differs, the draft stays unpublished"
ditto -x -k "$WORK/back/$ZIP" "$WORK/back"
Scripts/verify_app.sh "$WORK/back/InternalSoundRecorder.app" "$VERSION" || die "the uploaded app failed its checks, the draft stays unpublished"

# 4. Publish as a pre-release. v1.7.1 must stay Latest until the final audit.
gh release edit "$TAG" -R "$REPO" --draft=false --prerelease --latest=false > /dev/null
LATEST=$(gh api "repos/$REPO/releases/latest" --jq .tag_name)
[ "$LATEST" = v1.7.1 ] || die "published, but Latest is now $LATEST. Stop and tell the user."
echo "released $TAG, sha256 $SHA"
gh release view "$TAG" -R "$REPO" --json url,isPrerelease,assets --jq '"  \(.url)  prerelease=\(.isPrerelease)  assets=\([.assets[].name]|join(","))"'
