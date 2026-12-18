#!/bin/bash
# Build a standalone app. The default UI is NSH. All outputs stay under target/.
set -euo pipefail
cd "$(dirname "$0")/.."
platform=${1:-mac}
action=${2:-build}
profile=${PROFILE:-debug}
bundle=org.minifish.aeroboard
args=(--locked)
[[ "$action" == build || "$action" == run ]] || { echo "Expected build or run" >&2; exit 2; }
case "$profile" in
    debug) ;;
    release) args+=(--release) ;;
    *) echo "PROFILE must be debug or release" >&2; exit 2 ;;
esac
case "$platform" in
    mac) triple=""; export MACOSX_DEPLOYMENT_TARGET=14.0 ;;
    sim) triple=aarch64-apple-ios-sim ;;
    device) triple=aarch64-apple-ios ;;
    *) echo "Usage: scripts/apple.sh mac|sim|device [build|run]" >&2; exit 2 ;;
esac
if [[ -n "$triple" ]]; then
    args+=(--target "$triple")
    export IPHONEOS_DEPLOYMENT_TARGET=17.0
fi
if [[ "$platform" == device && -n "${IOS_TEAM:-}" ]]; then
    if [[ -n "${IOS_PROFILE:-}${IOS_SIGN_IDENTITY:-}" ]]; then
        echo "Use IOS_TEAM alone for automatic signing or IOS_PROFILE and IOS_SIGN_IDENTITY for manual signing." >&2
        exit 2
    fi
    : "${DEVICE_ID:?Set DEVICE_ID to the target iPhone hardware UDID for automatic signing}"
fi
target="${CARGO_TARGET_DIR:-target}"
app="$target/apple/$platform/$profile/AeroBoard.app"
bin="$target/${triple:+$triple/}$profile/aeroboard"
stage="$(mktemp -d "${TMPDIR:-/tmp}/aeroboard.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
out="$stage/AeroBoard.app"
plutil -lint apple/Info.plist
cp apple/Info.plist "$stage/Info.plist"
exclude=Alpine.jpg
case "${AEROBOARD_UI:-nsh}" in
    nsh) cargo build --bin aeroboard "${args[@]}" ;;
    swiftui)
        bundle+=.swiftui
        app="$target/apple/swiftui/$platform/$profile/AeroBoard SwiftUI.app"
        exclude=""
        plutil -replace CFBundleIdentifier -string "$bundle" "$stage/Info.plist"
        for key in CFBundleDisplayName CFBundleName; do
            plutil -replace "$key" -string "AeroBoard SwiftUI" "$stage/Info.plist"
        done
        case "$platform" in
            mac) sdk=macosx; arch="arm64-apple-macosx$MACOSX_DEPLOYMENT_TARGET" ;;
            sim) sdk=iphonesimulator; arch="arm64-apple-ios$IPHONEOS_DEPLOYMENT_TARGET-simulator" ;;
            device) sdk=iphoneos; arch="arm64-apple-ios$IPHONEOS_DEPLOYMENT_TARGET" ;;
        esac
        cargo rustc --lib --crate-type staticlib --no-default-features --features swiftui "${args[@]}"
        flags=(-D DEBUG)
        if [[ "$profile" == release ]]; then flags=(-O); fi
        bin="$stage/aeroboard"
        xcrun --sdk "$sdk" swiftc -target "$arch" -swift-version 6 -module-name AeroBoardSwift \
            -parse-as-library -whole-module-optimization -import-objc-header apple/SwiftUI/AeroBoard.h "${flags[@]}" \
            apple/SwiftUI/*.swift "$target/${triple:+$triple/}$profile/libaeroboard.a" \
            -framework Network -framework Security -framework CoreFoundation -Xlinker -dead_strip -o "$bin"
        resources="$out"
        if [[ "$platform" == mac ]]; then resources="$out/Contents/Resources"; fi
        mkdir -p "$resources"
        cp apple/SwiftUI/Alpine.jpg "$resources/"
        ;;
    *) echo "AEROBOARD_UI must be nsh or swiftui" >&2; exit 2 ;;
esac
if [[ "$platform" != mac ]]; then
    mkdir -p "$out"
    plist="$out/Info.plist"
    cp "$stage/Info.plist" "$plist"
    plutil -insert UILaunchScreen -json '{}' "$plist"
    plutil -insert UIApplicationSceneManifest -json '{"UIApplicationSupportsMultipleScenes":false}' "$plist"
    plutil -insert UIUserInterfaceStyle -string Light "$plist"
    plutil -insert UISupportedInterfaceOrientations -json '["UIInterfaceOrientationPortrait"]' "$plist"
fi
if [[ "$platform" == mac ]]; then
    mkdir -p "$out/Contents/"{MacOS,Resources}
    cp "$stage/Info.plist" "$out/Contents/Info.plist"
    cp "$bin" "$out/Contents/MacOS/AeroBoard"
    plutil -insert LSMinimumSystemVersion -string 14.0 "$out/Contents/Info.plist"
    icons="$stage/AppIcon.iconset"
    mkdir "$icons"
    png=apple/Assets.xcassets/AppIcon.appiconset/AppIcon.png
    for size in 16 32 128 256 512; do
        sips -Z "$size" "$png" --out "$icons/icon_${size}x${size}.png" >/dev/null
        sips -Z "$((2 * size))" "$png" --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns "$icons" -o "$out/Contents/Resources/AppIcon.icns"
    plutil -insert CFBundleIconFile -string AppIcon "$out/Contents/Info.plist"
    codesign --force --timestamp=none --sign "${MAC_SIGN_IDENTITY:--}" "$out"
elif [[ "$platform" == device && -n "${IOS_TEAM:-}" ]]; then
    # Cargo owns the build profile. Xcode packages the same binary for development.
    binary="$(cd "$(dirname "$bin")" && pwd)/aeroboard"
    xcodebuild -project apple/Device.xcodeproj -scheme AeroBoard -configuration Debug \
        -destination "platform=iOS,id=$DEVICE_ID" -derivedDataPath "$stage/DeviceSigning" \
        -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
        "DEVELOPMENT_TEAM=$IOS_TEAM" "AEROBOARD_BIN=$binary" \
        "PRODUCT_BUNDLE_IDENTIFIER=$bundle" "EXCLUDED_SOURCE_FILE_NAMES=$exclude" \
        "INFOPLIST_FILE=$plist" "CONFIGURATION_BUILD_DIR=$stage/signed" build
    out="$stage/signed/AeroBoard.app"
    test -f "$out/embedded.mobileprovision"
else
    cp "$bin" "$out/AeroBoard"
    plutil -insert MinimumOSVersion -string "$IPHONEOS_DEPLOYMENT_TARGET" "$plist"
    plutil -insert UIDeviceFamily -json '[1]' "$plist"
    sdk=iphoneos
    if [[ "$platform" == sim ]]; then sdk=iphonesimulator; fi
    xcrun actool --platform "$sdk" --target-device iphone --minimum-deployment-target "$IPHONEOS_DEPLOYMENT_TARGET" \
        --app-icon AppIcon --output-partial-info-plist "$stage/icons.plist" --compile "$out" \
        --output-format human-readable-text --warnings --errors "$PWD/apple/Assets.xcassets"
    /usr/libexec/PlistBuddy -c "Merge '$stage/icons.plist'" "$plist"
    if [[ "$platform" == sim ]]; then
        plutil -insert CFBundleSupportedPlatforms -json '["iPhoneSimulator"]' "$plist"
        codesign --force --timestamp=none --sign - "$out"
    else
        plutil -insert CFBundleSupportedPlatforms -json '["iPhoneOS"]' "$plist"
        if [[ -n "${IOS_PROFILE:-}" && -n "${IOS_SIGN_IDENTITY:-}" ]]; then
            security cms -D -i "$IOS_PROFILE" -o "$stage/profile.plist"
            team="$(plutil -extract TeamIdentifier.0 raw "$stage/profile.plist")"
            prefix="$(plutil -extract ApplicationIdentifierPrefix.0 raw "$stage/profile.plist")"
            pattern="$(plutil -extract Entitlements.application-identifier raw "$stage/profile.plist")"
            [[ "$prefix.$bundle" == $pattern ]] || { echo 'Provisioning profile does not cover this app.' >&2; exit 1; }
            cp "$IOS_PROFILE" "$out/embedded.mobileprovision"
            entitlements="$stage/entitlements.plist"
            plutil -create xml1 "$entitlements"
            plutil -insert application-identifier -string "$prefix.$bundle" "$entitlements"
            /usr/libexec/PlistBuddy -c "Add :com.apple.developer.team-identifier string $team" "$entitlements"
            codesign --force --timestamp=none --entitlements "$entitlements" --sign "$IOS_SIGN_IDENTITY" "$out"
        elif [[ -n "${IOS_PROFILE:-}${IOS_SIGN_IDENTITY:-}" ]]; then
            echo "Device signing needs both IOS_PROFILE and IOS_SIGN_IDENTITY." >&2
            exit 2
        else
            echo "Device build only. Set IOS_TEAM and DEVICE_ID for automatic signing, or IOS_PROFILE and IOS_SIGN_IDENTITY for manual signing."
            [[ "$action" != run ]] || exit 1
        fi
    fi
fi
if [[ "$platform" != device || -e "$out/embedded.mobileprovision" ]]; then
    codesign --verify --strict "$out"
fi
mkdir -p "$(dirname "$app")"
rm -rf "$app"
mv "$out" "$app"
echo "$app"
if [[ "$action" == run ]]; then
    case "$platform" in
        mac) open -n "$app" ;;
        sim)
            sim="${SIM_ID:-booted}"
            xcrun simctl bootstatus "$sim" -b
            xcrun simctl install "$sim" "$app"
            xcrun simctl launch --terminate-running-process "$sim" "$bundle" ;;
        device)
            xcrun devicectl device install app --device "${DEVICE_ID:?Set DEVICE_ID}" "$app"
            xcrun devicectl device process launch --device "$DEVICE_ID" "$bundle" ;;
    esac
fi
