#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 Scripts/verify-fork.py
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s Scripts -p test_fork_policy.py

# The test host uses injected services. No Input Monitoring or posting grants are needed.
mkdir -p build
results=$(mktemp -d "$PWD/build/test-results.XXXXXXXX")
trap 'rm -rf "$results"' EXIT
bundle="$results/Tests.xcresult"
xcodebuild test -quiet -project '⌘英かな.xcodeproj' -scheme '⌘英かな' \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$PWD/build/TestDerivedData" \
  -disableAutomaticPackageResolution -onlyUsePackageVersionsFromResolvedFile \
  -enableCodeCoverage YES -resultBundlePath "$bundle" \
  CODE_SIGN_IDENTITY='-' CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO

xcrun xcresulttool get test-results summary --path "$bundle" > "$results/summary.json"
python3 - "$results/summary.json" <<'PY'
import json
import sys
from pathlib import Path

result = json.loads(Path(sys.argv[1]).read_text())
if result["failedTests"] or not result["passedTests"]:
    sys.exit("No passing tests or an unexpected test failure")
print(f'{result["passedTests"]} tests passed, {result["skippedTests"]} skipped')
PY
xcrun xccov view --report --only-targets "$bundle" > "$results/coverage"
cat "$results/coverage"
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  { printf '### Test coverage\n\n```\n'; cat "$results/coverage"; printf '```\n'; } >> "$GITHUB_STEP_SUMMARY"
fi
