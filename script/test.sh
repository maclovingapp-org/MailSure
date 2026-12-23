#!/bin/bash
# Runs MailSure's tests.
#
#   script/test.sh          core package tests (headless: pre-checks, Reacher client, Fly.io deployer against a
#                           fake API, bulk pacing, CSV, history)
#   script/test.sh --app    also the app-hosted tests (they launch the app as a test host)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED="$HOME/Library/Developer/Xcode/DerivedData/MailSure-local"
swift test --package-path "$ROOT/Packages/MailSureCore" --scratch-path "$DERIVED/spm"
if [ "${1:-}" = "--app" ]; then
  xcodebuild -project "$ROOT/MailSure.xcodeproj" -scheme MailSure -configuration Debug \
    -derivedDataPath "$DERIVED" -destination 'platform=macOS' -allowProvisioningUpdates test
fi
