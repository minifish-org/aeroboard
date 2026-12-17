#!/bin/bash
# Target an explicitly selected simulator, avoiding parallel clones and user saves.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SIM_ID:?Set SIM_ID to a simulator UDID}"
xcrun simctl bootstatus "$SIM_ID" -b
PROFILE=debug scripts/apple.sh sim
xcrun simctl install "$SIM_ID" "${CARGO_TARGET_DIR:-target}/apple/sim/debug/AeroBoard.app"
xcodebuild test -project apple/UITests.xcodeproj -scheme UITests \
    -destination "platform=iOS Simulator,id=$SIM_ID" -parallel-testing-enabled NO \
    -derivedDataPath target/apple/UITests "$@"
