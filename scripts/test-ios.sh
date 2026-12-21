#!/bin/bash
# Build first so the compiler and the simulator do not compete during a cold launch.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -z "${SIM_ID:-}" || "$SIM_ID" == booted ]]; then
    # Use the existing phone or tablet. A watch or TV paired with it doesn't count.
    SIM_ID="$(xcrun simctl list devices booted | awk '
        /^-- / { ios = ($2 == "iOS") }
        ios && $NF == "(Booted)" { id = $(NF-1); gsub(/[()]/, "", id); print id }
    ')"
    if [[ -z "$SIM_ID" || "$SIM_ID" == *$'\n'* ]]; then
        echo "Boot one iPhone or iPad simulator, or set SIM_ID to the desired UDID." >&2
        exit 2
    fi
fi
export SIM_ID
if [[ "${1:-}" == purchase || "${1:-}" == checkout ]]; then
    # Only the app host can see the app's StoreKit transaction history.
    # Run the local catalog tests, then optionally tap through a purchase
    # from SwiftUI and refund that very transaction in the same test host.
    store_options=(-quiet -jobs 2 -project AeroBoard.xcodeproj -scheme Purchases
        -destination "platform=iOS Simulator,id=$SIM_ID" -derivedDataPath .build/apple/PurchaseTests
        -parallel-testing-enabled NO -collect-test-diagnostics never
        'AEROBOARD_TEST_HOST=$(BUILT_PRODUCTS_DIR)/AeroBoard.app/AeroBoard'
        AEROBOARD_APP_ID=org.minifish.aeroboard.testing)
    suite=AeroBoardCoreTests/GameStoreTests
    # Start a fresh install with the local catalog before the first payment.
    # A cold simulator can route that first payment to the Apple ID sign-in sheet.
    xcodebuild "${store_options[@]}" -only-testing:"$suite/testLocalCatalog" test
    xcodebuild "${store_options[@]}" -only-testing:"$suite" \
        -skip-testing:"$suite/testLocalCatalog" -skip-testing:"$suite/testRefundFromUI" test
    if [[ "$1" == checkout ]]; then
        export TEST_RUNNER_AEROBOARD_CHECKOUT=1
        "$0" checkout-ui
        xcodebuild "${store_options[@]}" -only-testing:"$suite/testRefundFromUI" test
    fi
    exit
fi
AEROBOARD_TESTING=1 PROFILE=debug scripts/apple.sh sim
options=(-jobs 2 -project AeroBoard.xcodeproj -scheme UITests
    -destination "platform=iOS Simulator,id=$SIM_ID" -parallel-testing-enabled NO
    -collect-test-diagnostics never -derivedDataPath .build/apple/UITests)
xcodebuild build-for-testing -quiet "${options[@]}"
peer_test=""
case "${1:-}" in
    nearby) peer_test=testSimulatorAgainstMac ;;
    lobby) peer_test=testSharedLobbySimulatorAgainstMac ;;
    fleet) peer_test=testFleetSimulatorAgainstMac ;;
    route) peer_test=testRouteSimulatorAgainstGroup ;;
esac
if [[ -n "$peer_test" ]]; then swift build -j 2 --build-tests; fi

xcrun simctl bootstatus "$SIM_ID" -b
xcrun simctl install "$SIM_ID" .build/apple/ui/sim/debug/AeroBoard.app
if [[ "${1:-}" == access ]]; then
    xcodebuild test-without-building "${options[@]}" -only-testing:UITests/UITests/testGuestAccess
elif [[ "${1:-}" == checkout-ui ]]; then
    xcodebuild test-without-building "${options[@]}" -only-testing:UITests/UITests/testCheckout
elif [[ "${1:-}" == experience ]]; then
    xcodebuild test-without-building "${options[@]}" \
        -only-testing:UITests/UITests/testChinesePlay -only-testing:UITests/UITests/testChineseGuest \
        -only-testing:UITests/UITests/testResumeAndSound
elif [[ "${1:-}" == home ]]; then
    xcodebuild test-without-building "${options[@]}" -only-testing:UITests/UITests/testHomeSwitching
elif [[ "${1:-}" == route-local ]]; then
    xcodebuild test-without-building "${options[@]}" -only-testing:UITests/UITests/testRouteLocal
elif [[ -n "$peer_test" ]]; then
    # The Swift peer test coordinates the two test runners outside the app.
    AEROBOARD_SIMULATOR_TEST=1 swift test --skip-build --filter "PeerUITests/$peer_test"
else
    xcodebuild test-without-building "${options[@]}" \
        -only-testing:UITests/UITests/testOfflineGame -only-testing:UITests/UITests/testControls \
        -only-testing:UITests/UITests/testSameDeviceGame "$@"
fi
