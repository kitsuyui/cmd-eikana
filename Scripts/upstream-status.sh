#!/bin/bash
# Fetch data for review. Never merge, build, run upstream code, or update the reviewed baseline.
set -euo pipefail
cd "$(dirname "$0")/.."
EXPECTED='https://github.com/dominion525/cmd-eikana.git'
if ! git remote get-url upstream >/dev/null 2>&1; then
  git remote add upstream "$EXPECTED"
fi
[ "$(git remote get-url upstream)" = "$EXPECTED" ] || {
  echo 'Unexpected upstream URL; inspect git remote -v before continuing.' >&2; exit 1;
}
git remote set-url --push upstream disabled://upstream-read-only
git fetch --no-tags upstream '+refs/heads/master:refs/remotes/upstream/master'
BASE=$(cat UPSTREAM_REVISION)
git cat-file -e "${BASE}^{commit}"
git merge-base --is-ancestor "$BASE" upstream/master || {
  echo 'Upstream history diverged from the recorded baseline. Manual investigation required.' >&2; exit 1;
}
printf '\nRecorded upstream: %s\nCandidate: ' "$BASE"
git rev-parse upstream/master
git log --oneline "${BASE}..upstream/master"
git diff --stat "$BASE" upstream/master
printf '\nReview the complete diff before merging: git diff %s upstream/master\n' "$BASE"
