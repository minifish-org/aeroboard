#!/bin/bash
# Build or run the same SwiftUI target as Xcode. No signing information is stored in the project.
set -euo pipefail
cd "$(dirname "$0")/.."
platform=${1:-mac}
action=${2:-build}
profile=${PROFILE:-debug}
bundle=org.minifish.aeroboard
root="$PWD/.build/apple"
options=(-quiet -jobs 2)
local_sign=false
case "$profile" in
    debug) configuration=Debug ;;
    release) configuration=Release ;;
    *) echo "PROFILE must be debug or release" >&2; exit 2 ;;
esac
[[ "$action" == build || "$action" == run ]] || { echo "Expected build or run" >&2; exit 2; }
if [[ "${AEROBOARD_TESTING:-}" == 1 ]]; then
    [[ "$platform" != device && "$profile" == debug ]] || exit 2
    root="$root/ui"
    bundle+=.testing
fi
case "$platform" in
    mac)
        sdk=macosx
        destination="platform=macOS,arch=$(uname -m)"
        options+=(CODE_SIGN_IDENTITY=-)
        ;;
    sim)
        sdk=iphonesimulator
        # Share one asset catalog and signature across iPhone and iPad. With a
        # device-specific destination, Xcode can re-thin Assets.car on a device
        # switch without signing the cached bundle again. SIM_ID selects where
        # to install and launch the universal simulator product below.
        destination="generic/platform=iOS Simulator"
        ;;
    device)
        sdk=iphoneos
        destination="generic/platform=iOS"
        if [[ -n "${IOS_TEAM:-}" ]]; then
            [[ -z "${IOS_PROFILE:-}${IOS_SIGN_IDENTITY:-}" ]] || { echo "Choose one signing method." >&2; exit 2; }
            destination="platform=iOS,id=${DEVICE_ID:?Set DEVICE_ID for automatic signing}"
            options+=("DEVELOPMENT_TEAM=$IOS_TEAM" -allowProvisioningUpdates -allowProvisioningDeviceRegistration)
        elif [[ -n "${IOS_PROFILE:-}${IOS_SIGN_IDENTITY:-}" ]]; then
            : "${IOS_SIGN_IDENTITY:?Set IOS_SIGN_IDENTITY and IOS_PROFILE}"
            provision="$(security cms -D -i "${IOS_PROFILE:?Use an installed development profile}")"
            team="$(plutil -extract TeamIdentifier.0 raw - <<<"$provision")"
            prefix="$(plutil -extract ApplicationIdentifierPrefix.0 raw - <<<"$provision")"
            pattern="$(plutil -extract Entitlements.application-identifier raw - <<<"$provision")"
            [[ "$prefix.$bundle" == $pattern ]] || { echo "Profile does not cover this app." >&2; exit 1; }
            [[ "$(plutil -extract Entitlements.get-task-allow raw - <<<"$provision")" == true ]] ||
                { echo "Use a development provisioning profile." >&2; exit 1; }
            options+=(CODE_SIGNING_ALLOWED=NO)
            local_sign=true
        else
            [[ "$action" != run ]] || { echo "A device run needs development signing." >&2; exit 2; }
            options+=(CODE_SIGNING_ALLOWED=NO)
            root="$root/unsigned"
        fi
        ;;
    *) echo "Usage: scripts/apple.sh mac|sim|device [build|run]" >&2; exit 2 ;;
esac

out="$root/$platform/$profile"
app="$out/AeroBoard.app"
xcodebuild "${options[@]}" -project AeroBoard.xcodeproj -scheme AeroBoard \
    -configuration "$configuration" -sdk "$sdk" -destination "$destination" \
    -derivedDataPath "$root/DerivedData-$platform" "CONFIGURATION_BUILD_DIR=$out" \
    "PRODUCT_BUNDLE_IDENTIFIER=$bundle" build
if [[ "$platform" == mac && -n "${MAC_SIGN_IDENTITY:-}" ]]; then
    codesign --force --timestamp=none --options runtime --preserve-metadata=entitlements --sign "$MAC_SIGN_IDENTITY" "$app"
elif [[ "$local_sign" == true ]]; then
    # Xcode-managed development profiles cannot be selected under Manual signing.
    # Use the supplied local identity without contacting the developer portal.
    entitlements="$(mktemp "${TMPDIR:-/tmp}/AeroBoard.XXXXXXXX")"
    trap 'rm -f "$entitlements"' EXIT
    plutil -create xml1 "$entitlements"
    plutil -insert application-identifier -string "$prefix.$bundle" "$entitlements"
    /usr/libexec/PlistBuddy -c "Add :com.apple.developer.team-identifier string $team" "$entitlements"
    cp "$IOS_PROFILE" "$app/embedded.mobileprovision"
    codesign --force --timestamp=none --entitlements "$entitlements" --sign "$IOS_SIGN_IDENTITY" "$app"
fi
if [[ "$root" != */unsigned ]]; then
    codesign --verify --strict "$app"
    if [[ "$platform" == device ]]; then test -f "$app/embedded.mobileprovision"; fi
fi
echo "$app"
if [[ "$action" == run ]]; then
    case "$platform" in
        mac) open -n "$app" ;;
        sim)
            sim=${SIM_ID:-booted}
            xcrun simctl bootstatus "$sim" -b
            xcrun simctl install "$sim" "$app"
            xcrun simctl launch --terminate-running-process "$sim" "$bundle" ;;
        device)
            xcrun devicectl device install app --device "${DEVICE_ID:?Set DEVICE_ID}" "$app"
            xcrun devicectl device process launch --device "$DEVICE_ID" "$bundle" ;;
    esac
fi
