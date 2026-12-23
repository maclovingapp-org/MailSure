#!/bin/bash
# Renders every screen offscreen to PNG files, several at a time. Nothing appears on the desktop.
#   script/shots.sh [screen-prefix ...]   e.g. script/shots.sh bulk history
set -euo pipefail
APP="$HOME/Library/Developer/Xcode/DerivedData/MailSure-local/Build/Products/Debug/MailSure.app"
OUT="$HOME/Library/Containers/com.macloving.mailsure/Data/shots"
[ $# -gt 0 ] || set -- onboarding check-empty,check-result check-undeliverable,check-risky verify-1,verify-2,verify-3 verify-4,verify-5,verify-6 verify-7,verify-8,verify-9 verify-history,verify-bulk,verify-sheet bulk history settings
status=0; pids=()
for only in "$@"; do
  "$APP/Contents/MacOS/MailSure" -MailSureShots "$OUT" -MailSureShotsOnly "$only" 2>/dev/null & pids+=($!)
done
for pid in "${pids[@]}"; do wait "$pid" || status=1; done
echo "$OUT"
exit $status
