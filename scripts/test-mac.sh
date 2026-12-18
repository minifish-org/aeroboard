#!/bin/bash
# This test brings the debug window to the front and uses real clicks and keys.
set -euo pipefail
cd "$(dirname "$0")/.."
CARGO_TARGET_DIR=target PROFILE=debug scripts/apple.sh mac
export TEST_RUNNER_AEROBOARD_UI="${AEROBOARD_UI:-nsh}"
app="$PWD/target/apple/mac/debug/AeroBoard.app"
if [[ "$TEST_RUNNER_AEROBOARD_UI" == swiftui ]]; then
    app="$PWD/target/apple/swiftui/mac/debug/AeroBoard SwiftUI.app"
fi
if [[ "${1:-}" == offline ]]; then
    shift
    # Launch the process under the policy before attaching XCTest. Its own
    # runner cannot apply a second sandbox to a child on recent macOS.
    root="$PWD/target/apple/MacUITests/profiles"
    mkdir -p "$root"
    profile="$(mktemp -d "$root/offline.XXXXXXXX")"
    AEROBOARD_SAVES="$profile" /usr/bin/sandbox-exec -p '(version 1) (allow default) (deny network*)' \
        "$app/Contents/MacOS/AeroBoard" >"$profile/app.log" 2>&1 &
    pid=$!
    function stop_test_window() {
        if jobs -pr | grep -qx "$pid"; then kill -TERM "$pid"; fi
    }
    trap stop_test_window EXIT
    export TEST_RUNNER_AEROBOARD_OFFLINE_PID="$pid"
    echo "Started network-denied AeroBoard process $pid"
fi
xcodebuild test -project apple/UITests.xcodeproj -scheme UITests -sdk macosx \
    -destination 'platform=macOS,arch=arm64' -parallel-testing-enabled NO -collect-test-diagnostics never \
    -derivedDataPath target/apple/MacUITests -only-testing:UITests/UITests/testDesktop "$@"
