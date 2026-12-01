#!/usr/bin/env bash
# Merges a phase PR, but only for the exact commit the user has tested. Usage: Scripts/merge.sh <pr-number>
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
PR=${1:?usage: Scripts/merge.sh <pr-number>}
REPO=aakpro/MacAudioRecorder
die() { echo "merge: $*" >&2; exit 1; }
BRANCH=$(git branch --show-current)
[[ "$BRANCH" == phase/* ]] || die "not on a phase branch"
git diff --quiet HEAD -- || die "uncommitted changes"
SHA=$(git rev-parse HEAD)
grep -q '^PASSED' ".verify/$SHA.txt" 2>/dev/null || die "the user has not passed 'make verify' for $SHA"
read -r OID HEAD_NAME BASE STATE MERGEABLE < <(gh pr view "$PR" -R "$REPO" --json headRefOid,headRefName,baseRefName,state,mergeable --jq '[.headRefOid,.headRefName,.baseRefName,.state,.mergeable]|@tsv')
[ "$OID" = "$SHA" ] || die "PR head $OID is not the tested commit $SHA"
[ "$HEAD_NAME" = "$BRANCH" ] || die "PR branch is $HEAD_NAME"
[ "$BASE" = main ] || die "PR base is $BASE"
[ "$STATE" = OPEN ] || die "PR is $STATE"
[ "$MERGEABLE" = MERGEABLE ] || die "PR is $MERGEABLE, try again in a minute"
gh pr merge "$PR" -R "$REPO" --merge --match-head-commit "$SHA"
git checkout -q main
git pull -q --ff-only origin main
echo "merged PR $PR, main is now $(git rev-parse --short HEAD)"
