#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 Scripts/verify-fork.py
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s Scripts -p test_fork_policy.py
xcodebuild test -quiet -project '⌘英かな.xcodeproj' -scheme '⌘英かな' \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$PWD/build/TestDerivedData" \
  -disableAutomaticPackageResolution -onlyUsePackageVersionsFromResolvedFile \
  CODE_SIGN_IDENTITY='-' CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO
