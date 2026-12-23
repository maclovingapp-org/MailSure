#!/bin/bash
# Builds MailSure and launches the real .app bundle.
#
#   script/build_and_run.sh            Debug build, then open it
#   script/build_and_run.sh --release  Release build (arm64, Hardened Runtime), then open it
#   script/build_and_run.sh --build-only [--release]
#
# DerivedData lives outside this SMB folder. When several Macloving apps build at once on this
# Mac, the build goes through the shared build-slot script if it exists. Nothing here signs with Developer ID,
# notarizes or uploads.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG=Debug
LAUNCH=1
for arg in "$@"; do
  case "$arg" in
    --release) CONFIG=Release ;;
    --build-only) LAUNCH=0 ;;
    *) echo "usage: $0 [--release] [--build-only]" >&2; exit 64 ;;
  esac
done
DERIVED="$HOME/Library/Developer/Xcode/DerivedData/MailSure-local"
command -v xcodegen >/dev/null && (cd "$ROOT" && xcodegen generate --quiet)
xcodebuild -project "$ROOT/MailSure.xcodeproj" -scheme MailSure -configuration "$CONFIG" \
  -derivedDataPath "$DERIVED" -destination 'platform=macOS' -allowProvisioningUpdates build -quiet
APP="$DERIVED/Build/Products/$CONFIG/MailSure.app"
codesign --verify --deep --strict "$APP"
echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/MailSure"))"
if [ "$LAUNCH" = 1 ]; then
  pkill -x MailSure 2>/dev/null || true
  open -n "$APP"
fi
