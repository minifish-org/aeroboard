#!/bin/bash
# Build first so the compiler and the simulator do not compete during a cold launch.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SIM_ID:?Set SIM_ID to a simulator UDID}"
AEROBOARD_TESTING=1 PROFILE=debug scripts/apple.sh sim
options=(-jobs 2 -project AeroBoard.xcodeproj -scheme UITests
    -destination "platform=iOS Simulator,id=$SIM_ID" -parallel-testing-enabled NO
    -collect-test-diagnostics never -derivedDataPath .build/apple/UITests)
xcodebuild build-for-testing -quiet "${options[@]}"
peer_test=""
case "${1:-}" in
    nearby) peer_test=testSimulatorAgainstMac ;;
    fleet) peer_test=testFleetSimulatorAgainstMac ;;
    route) peer_test=testRouteSimulatorAgainstGroup ;;
esac
if [[ -n "$peer_test" ]]; then swift build -j 2 --build-tests; fi

xcrun simctl bootstatus "$SIM_ID" -b
xcrun simctl install "$SIM_ID" .build/apple/ui/sim/debug/AeroBoard.app
if [[ "${1:-}" == route-local ]]; then
    xcodebuild test-without-building "${options[@]}" -only-testing:UITests/UITests/testRouteLocal
elif [[ -n "$peer_test" ]]; then
    # The Swift peer test coordinates the two test runners outside the app.
    AEROBOARD_SIMULATOR_TEST=1 swift test --skip-build --filter "PeerUITests/$peer_test"
else
    xcodebuild test-without-building "${options[@]}" \
        -only-testing:UITests/UITests/testOfflineGame -only-testing:UITests/UITests/testControls \
        -only-testing:UITests/UITests/testSameDeviceGame "$@"
fi
