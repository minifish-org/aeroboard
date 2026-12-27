# Release checklist

## Store record

Use the existing App Store Connect record **6849515137** for both platforms. The bundle ID and SKU are `org.minifish.aeroboard`. Check the version and build in the [Xcode project](../AeroBoard.xcodeproj/project.pbxproj). Assign a fresh build number to a new binary. Manage mobile and Mac versions separately.

| Setting | Reference |
| --- | --- |
| English (US) | AeroBoard: Travel Board Games · Tabletop games for travelers |
| Simplified Chinese | AeroBoard：旅行桌游 · 黑白棋、海战棋与航线争夺战 |
| Categories | Games / Board / Strategy |
| Mobile only | Full Game, non-consumable `org.minifish.aeroboard.full`, Apple ID **6849515559** |
| Public URLs | [Support](https://github.com/minifish-org/aeroboard/blob/main/SUPPORT.md) · [English policy](https://raw.githubusercontent.com/minifish-org/aeroboard/main/apple/Privacy.txt) · [Chinese policy](https://raw.githubusercontent.com/minifish-org/aeroboard/main/Sources/AeroBoard/Privacy-zh-Hans.txt) |

- Verify agreements, tax, banking, team, [rights](../RIGHTS.md), icon, age rating, contact, accessibility, data practices and [privacy manifest](../apple/PrivacyInfo.xcprivacy). Answer [export compliance](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/) from the actual dependencies, including Apple TLS, Security and CryptoKit. Check public URLs signed out and compare both policies byte-for-byte with the archive.
- Check the [access model](nearby.md#access), localized prices and [purchase metadata](https://developer.apple.com/help/app-store-connect/reference/in-app-purchases-and-subscriptions/in-app-purchase-information/) including the 45-character description limit. Compare app and purchase storefronts individually. The December 2026 submission used free downloads, a US$2.99 mobile base price and 141 selected storefronts for each. Regional price counts do not establish availability. Decide separately on new storefronts.
- Capture current gameplay at [Apple’s accepted sizes](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/) for iPhone, iPad and Mac. Supply a separate purchase review image showing item and price. Exclude peer names, codes, personal data and test indicators. For previous listing copy and bilingual notes, run `git show 62e7c97:docs/release.md`.

## Archive and verify

Run the relevant [validation checks](validation.md), including mobile checkout for a mobile release. Use the **AeroBoard** scheme for ordinary builds, App Store sandbox and distribution. Keep the [local catalog](../apple/AeroBoard.storekit) confined to Purchases and the isolated tests.

Choose **Product → Archive** for the generic destination, or set `TEAM_ID` and run this from the repository root with installed signing profiles. Set `platform` to `iOS` or `macOS` per archive. Use `umask 022` during both archive and export inside a private directory. A `077` mask previously left `_CodeSignature/CodeResources` unreadable to other users and caused upload error 90255.

```sh
(
  set -eu
  umask 022
  platform=iOS
  mkdir -p .build
  out=$(mktemp -d "$PWD/.build/distribution.XXXXXXXX")
  archive="$out/AeroBoard-$platform.xcarchive"
  git ls-files -z Sources apple AeroBoard.xcodeproj | xargs -0 shasum -a 256 > "$out/inputs.sha256"
  xcodebuild -jobs 2 -project AeroBoard.xcodeproj -scheme AeroBoard \
    -configuration Release -destination "generic/platform=$platform" \
    -derivedDataPath "$out/DerivedData" -archivePath "$archive" \
    "DEVELOPMENT_TEAM=$TEAM_ID" CODE_SIGN_STYLE=Automatic archive
  shasum -a 256 -c "$out/inputs.sha256"
  app="$archive/Products/Applications/AeroBoard.app"
  binary="$app/AeroBoard"
  if [ "$platform" = macOS ]; then binary="$app/Contents/MacOS/AeroBoard"; fi
  codesign --verify --deep --strict "$app"
  codesign -d --entitlements - --xml "$app"
  xcrun lipo -archs "$binary"
  xcrun dwarfdump --uuid "$binary" "$archive/dSYMs/AeroBoard.app.dSYM"
  xcrun otool -L "$binary"
  echo "$archive"
)
```

- Match the recorded inputs to the release commit, binary UUIDs to dSYMs, and processed [Info.plist](../apple/Info.plist) to the intended ID, version, minimum OS, orientations, device families and Bonjour service. Check arm64 on mobile and arm64 plus x86_64 on Mac.
- Check covers, app icon, policy texts, both localized Local Network descriptions, Simplified Chinese strings including dynamic city names and format arguments, and byte-identical [sounds](../Sources/AeroBoard/Sounds). Verify the privacy manifest covers preferences, file timestamps and uptime.
- Exclude XCTest, StoreKitTest, `.storekit`, test transactions, `.testing`, `AEROBOARD_SAVES`, `AEROBOARD_TEST_ACCESS`, `AEROBOARD_TEST_HOST` and local signing secrets. Only mobile contains the purchase ID. Mac must omit StoreKit and include the migration plist and [sandbox entitlements](../apple/AeroBoard-macOS.entitlements) for network client, server and read-only user-selected files.

## Review and distribution

1. Validate and upload through Organizer. For CLI uploads use `xcodebuild -exportArchive` with a private export options plist, `method=app-store-connect`, `destination=upload` and `manageAppVersionAndBuildNumber=false`. Verify processing and compliance separately.
2. For internal testing, [manually add each requested build](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/) to **AeroBoard Internal**. Check **Testing**, then verify the installed app’s version, receipt, signature, UUIDs and preserved library. Test a free guest first. Use the [TestFlight sandbox](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testing-subscriptions-and-in-app-purchases-in-testflight/) for purchase, approval, restore on another device with the same account, offline relaunch, refund and guest reconnect. Record [device evidence](validation.md#physical-checks) separately.
3. Give reviewers the [play steps](../README.md#play), including solo play without login, **How to play → Privacy policy**, mobile buy/restore and a free cross-game invitation. For Mac include the incoming connection explanation below in both **App Review Information → Notes** and **App Sandbox Information → com.apple.security.network.server**.
4. For each intended platform, verify the selected build, review items and release option. Check the review submission and subsequent public storefront independently of upload and TestFlight status.

### Mac incoming connections

[Incoming Connections](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.network.server) lets [NWListener](../Sources/AeroBoardCore/Radio.swift) accept another player’s TLS connection during Nearby discovery or recovery. The inviter initiates the connection and both sides send moves on it. Home, Play AI and Same device never listen.

Leave the Mac waiting in **Reversi → Nearby** and invite it from another device. Verify the incoming game, name and code on the Mac. Decline before confirming to avoid a save, or confirm on both devices and compare the first move. Use `lsof -nP -a -p "$pid" -iTCP` to check for the listener while waiting and its disappearance on returning Home.
