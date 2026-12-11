#!/bin/sh
# Generates the Xcode project and builds the Mac app into App/build.noindex. Build only: it never installs.
# Usage: scripts/build-mac.sh [Debug|Release]. To install, run scripts/install-mac [Release|Debug].
set -e
cd "$(dirname "$0")/../App"
../scripts/generate-project.sh --quiet
status=0
log=$(xcodebuild -project Ledger.xcodeproj -scheme Ledger -configuration "${1:-Debug}" -destination 'platform=macOS' \
  -derivedDataPath build.noindex CODE_SIGNING_ALLOWED=YES build 2>&1) || status=$?
printf '%s\n' "$log" | grep -E "error:|BUILD" | head -20
[ "$status" -eq 0 ] || exit "$status"
echo "app: $(pwd)/build.noindex/Build/Products/${1:-Debug}/Ledger.app"
