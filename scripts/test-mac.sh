#!/bin/bash
# This test brings the debug window to the front and uses real clicks and keys.
set -euo pipefail
cd "$(dirname "$0")/.."
AEROBOARD_TESTING=1 PROFILE=debug scripts/apple.sh mac
app="$PWD/.build/apple/ui/mac/debug/AeroBoard.app"
options=(-jobs 2 -project AeroBoard.xcodeproj -scheme UITests -sdk macosx
    -destination "platform=macOS,arch=$(uname -m)" -parallel-testing-enabled NO
    -collect-test-diagnostics never -derivedDataPath .build/apple/MacUITests)
if [[ "${1:-}" == fleet || "${1:-}" == route ]]; then
    peer_test=testFleetDesktopAgainstPeer
    if [[ "$1" == route ]]; then peer_test=testRouteDesktopAgainstGroup; fi
    xcodebuild build-for-testing -quiet "${options[@]}"
    AEROBOARD_DESKTOP_TEST=1 swift test -j 2 --filter "PeerUITests/$peer_test"
    exit
fi
test_name=testDesktop
if [[ "${1:-}" == experience ]]; then
    test_name=testChinesePlay
    shift
fi
if [[ "${1:-}" == import ]]; then
    test_name=testImportSavedGames
    shift
fi
if [[ "${1:-}" == access ]]; then
    test_name=testGuestAccess
    shift
fi
if [[ "${1:-}" == route-local || "${1:-}" == home ]]; then
    if [[ "$1" == home ]]; then test_name=testHomeSwitching; else test_name=testRouteLocal; fi
    shift
    set -- offline "$@"
fi
if [[ "${1:-}" == offline ]]; then
    shift
    # Launch the process under the policy before attaching XCTest. Its own
    # runner cannot apply a second sandbox to a child on recent macOS.
    root="$PWD/.build/apple/MacUITests/profiles"
    mkdir -p "$root"
    profile="$(mktemp -d "$root/offline.XXXXXXXX")"
    AEROBOARD_SAVES="$profile" /usr/bin/sandbox-exec -p '(version 1) (allow default) (deny network*)' \
        "$app/Contents/MacOS/AeroBoard" -AppleLanguages '(en)' -AppleLocale en_US >"$profile/app.log" 2>&1 &
    pid=$!
    function stop_test_window() {
        if jobs -pr | grep -qx "$pid"; then kill -TERM "$pid"; fi
    }
    trap stop_test_window EXIT
    export TEST_RUNNER_AEROBOARD_OFFLINE_PID="$pid"
    echo "Started network-denied AeroBoard process $pid"
fi
xcodebuild test "${options[@]}" -only-testing:UITests/UITests/"$test_name" "$@"
