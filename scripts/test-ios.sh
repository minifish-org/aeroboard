#!/bin/bash
# Target an explicitly selected simulator, avoiding parallel clones and user saves.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SIM_ID:?Set SIM_ID to a simulator UDID}"
xcrun simctl bootstatus "$SIM_ID" -b
PROFILE=debug scripts/apple.sh sim
export TEST_RUNNER_AEROBOARD_UI="${AEROBOARD_UI:-nsh}"
app=sim/debug/AeroBoard.app
if [[ "$TEST_RUNNER_AEROBOARD_UI" == swiftui ]]; then app="swiftui/sim/debug/AeroBoard SwiftUI.app"; fi
xcrun simctl install "$SIM_ID" "${CARGO_TARGET_DIR:-target}/apple/$app"
if [[ "${1:-}" == nearby ]]; then
    # Run a second player outside the simulator, with verification through
    # the isolated XCTest runner. No test channel exists in the product.
    exec cargo test --locked --test simulator_peer -- --ignored --nocapture
fi
xcodebuild test -only-testing:UITests/UITests/testOfflineGame -only-testing:UITests/UITests/testControls \
    -project apple/UITests.xcodeproj -scheme UITests \
    -destination "platform=iOS Simulator,id=$SIM_ID" -parallel-testing-enabled NO -collect-test-diagnostics never \
    -derivedDataPath target/apple/UITests "$@"
