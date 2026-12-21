# AeroBoard 1.1 release checklist

Build 13 reached [internal TestFlight](validation.md#build-13-distribution) for iOS, iPadOS and macOS on 21 December 2026. It adds Simplified Chinese, sound effects and a shorter Resume list. AeroRoute now shows simultaneous flights and a breakdown of each airline’s fares and fees. Build 11 and later share the same Nearby lobby. See [Mac save migration](validation.md#importing-saved-games) for libraries from before build 9.

Both platforms use one App Store Connect record. Internal TestFlight distribution remains manual for the existing group. On 20 December 2026 we [submitted build 12](validation.md#app-store-submissions) with the first purchase on mobile and the app alone on Mac. On 21 December the mobile 1.0 version was available and we [submitted mobile 1.1 (13)](validation.md#build-13-app-review) with [automatic release after approval](https://developer.apple.com/help/app-store-connect/manage-your-apps-availability/select-an-app-store-version-release-option/). Mac 1.0 remained in the review queue. Mac 1.1 went to internal TestFlight only. The local Xcode catalog remains separate from the App Store Connect product.

## Product

| Setting | Value |
| --- | --- |
| App Store name | AeroBoard: Travel Board Games |
| Installed name | AeroBoard |
| App Store Apple ID | `6849515137` |
| Bundle ID and SKU | `org.minifish.aeroboard` |
| Categories | Games / Board / Strategy |
| Version | 1.1 (13) |
| iOS and iPadOS | Free download with one optional purchase |
| Availability | 141 storefronts selected at submission. Local rating and distribution rules apply. |
| macOS | Permanently free, no purchase UI, StoreKit observer or receipt requirement |
| One iOS non-consumable | `org.minifish.aeroboard.full` |
| In-App Purchase Apple ID | `6849515559` |
| Purchase availability | 141 storefronts selected, with 175 regional prices. New storefronts require a separate decision. |
| Reference name | Full Game |
| US base price | US$2.99 once. Let Apple set equivalent local prices and show StoreKit’s `displayPrice`. |
| Display name | AeroBoard Full Game |
| Description | Invite friends to Fleet Duel and AeroRoute. |
| App Support | [AeroBoard support](https://github.com/minifish-org/aeroboard/blob/main/SUPPORT.md) |
| Privacy policy | [AeroBoard privacy policy](https://raw.githubusercontent.com/minifish-org/aeroboard/main/apple/Privacy.txt) |
| Simplified Chinese privacy policy | [AeroBoard 隐私政策](https://raw.githubusercontent.com/minifish-org/aeroboard/main/Sources/AeroBoard/Privacy-zh-Hans.txt) |

Use the iPhone and iPad build for the purchase. Keep each [localized purchase description](https://developer.apple.com/help/app-store-connect/reference/in-app-purchases-and-subscriptions/in-app-purchase-information/) within 45 characters. Friends playing together do not need Family Sharing. One Mac or one unlocked mobile device invites up to three mobile guests. The mobile purchase does not transfer to the guests’ accounts. Keep the mobile app and Mac version in the [same app record](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-platforms/) when distributing both through Apple.

## English listing

**Name** — AeroBoard: Travel Board Games

**Subtitle** — Tabletop games for travelers

**Keywords** — reversi,board,strategy,travel,offline,nearby,friends,airlines,ships,pass and play

**Promotional text**

Share a board or play on your own screens. One person can invite the whole table, even when nobody has an internet connection.

**Description for iPhone and iPad**

Bring three tabletop games along for the trip. Play on the same device or connect nearby over Wi-Fi. No game accounts, ads or subscriptions.

Reversi is free. Flip discs against a friend on one screen, play on separate devices or challenge the built-in computer opponent.

In Fleet Duel, hide three ships and take turns firing across two private charts. A ripple tells you a ship is close.

In AeroRoute, two to four players compete for passengers across twelve cities. Choose one flight or pass. Everyone reveals their plans together. Share a device or play Nearby.

Join a friend’s invitation to any game for free. One optional purchase lets you invite friends to Fleet Duel and AeroRoute and start AeroRoute on a shared device. A Mac with AeroBoard can also invite you for free.

Games save on each device. To resume a shared game, bring the same players and devices back together. Nearby needs Wi-Fi and Local Network access. Buy or restore the full game while connected to the App Store.

**Mac listing**

Use the same introduction and game descriptions. Replace the final two paragraphs with the following.

All three games are free on Mac. Invite friends using iPhone, iPad or Mac, including friends using the free mobile version. Play Reversi or AeroRoute on the same Mac, or give everyone a private screen with Nearby.

Games save on each device. To resume a shared game, bring the same players and devices back together. Nearby needs Wi-Fi and Local Network access.

## Version 1.1 listing

The primary language remains English (US). The Simplified Chinese name is **AeroBoard：旅行桌游** and the subtitle is **黑白棋、海战棋与航线争夺战**. Keep the original screenshot sets for iPhone and iPad until localized replacements are available.

### What’s new

- Play in English or Simplified Chinese. AeroBoard follows your preferred language.
- Hear discs flip, shots land and planes take off. Turn sound effects on or off in Options.
- Resume shows up to three recent games. If you have just one, it opens right away. Find older games and results under Options → Manage saved games.
- In AeroRoute, watch everyone’s flights appear together and see how shared fares and airport fees affected each player’s score.

### 此版本的新增内容

- 新增简体中文，游戏会根据设备的语言偏好显示中文或英文。
- 落子、翻棋、开火和飞机起飞都有了音效。可在首页的“选项”里开关游戏音效。
- “继续游戏”最多显示三局，只有一局时点一下就能接着玩。旧对局和已结束的比赛仍可在“选项”中的“管理存档”里找到。
- 航线争夺战会同时揭晓各家的航班。回合结束后，可以查看每家的票款分成、机场费用和得分变化。

## Review notes for the shared lobby build

No game login or demo account is required. On the initial screen choose Reversi → Play AI for a solo game, or Same device for two people. Help → Privacy policy opens the bundled policy offline.

On iPhone or iPad, select Fleet Duel or AeroRoute → Unlock both games. The single non-consumable unlocks both games. Check the price, purchase once and choose Start playing. Nearby now allows invitations to both games, and AeroRoute shows Same device. Relaunch to verify persistence. A previous purchaser can open the same sheet and choose Restore purchases. Mac always includes all modes and has no purchase screen.

For the guest path, use a second mobile device without the purchase. Install the shared lobby build on both devices, enable Wi-Fi and allow Local Network access. On a Mac or unlocked mobile device open AeroRoute → Nearby. On the free device open Reversi → Nearby. The inviter selects the temporary name from the guest’s screen. Check that both devices display AeroRoute, compare all 12 code characters in person and confirm on both screens. Fleet Duel needs one guest. In AeroRoute invite one to three guests, then select Start with the displayed player count. Guests can finish the game, resume and vote on a rematch. There is no receipt exchange or account linking.

### Mac incoming connections

Keep the reason for [Incoming Connections](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.network.server) in both **App Review Information → Notes** and **App Sandbox Information → com.apple.security.network.server**. [Radio](../Sources/AeroBoardCore/Radio.swift) uses `NWListener` to advertise `_aeroboard._tcp` over Bonjour and accept incoming TLS connections from other players during Nearby discovery and reconnection. The inviting device initiates the connection. The receiving Mac responds over the same TCP connection and the players exchange moves. Discovery stops after pairing for a duel or on leaving Nearby. Home, Play AI and Same device do not start a listener.

To test the Mac as the receiver, no purchase is needed.

1. Enable Wi-Fi, allow Local Network access and select **Reversi → Nearby** on both devices.
2. Leave the Mac waiting. On the other device choose **Invite** next to the Mac's temporary name.
3. Check that the Mac shows **Invitation from**, Reversi and the same 12 characters as the other device. If they match, choose **Accept & verify** on Mac and **Codes match** on the inviter. Play one move and check both boards. For a test without a new save, decline before confirming.

## Archive and submit

1. Verify rights, icon, age rating, country availability, support contact, privacy responses, accessibility answers and export compliance. The app uses Apple TLS and CryptoKit for identity, signatures and commitments. Complete Apple’s encryption questionnaire before setting any exemption flag. The support page accepts public reports. Confirm the [contact information required in each storefront](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/) before submission.
2. Check the explicit bundle identifier, developer agreements, tax and banking setup. Choose the distribution team in Xcode. Reuse the existing app and mobile non-consumable. Verify their prices and localization. App availability for public release is a separate decision from purchase availability. Configure mobile and macOS versions separately. Do not load the Xcode test catalog in the App Store sandbox.
3. Run the [test commands](../README.md#verification), including `scripts/test-ios.sh checkout`. Review [measured results](validation.md) and repeat the hardware checks below. For an interactive local transaction choose the Purchases scheme with an iPhone or iPad simulator. The normal AeroBoard scheme has no test storefront.
4. Use Product → Archive with **AeroBoard**, Release, and the generic iOS and Mac destinations. Alternatively run the commands below with a development team and installed signing profiles. Keep the output directory private and outside Git. Use the standard file creation mask `022` for both archiving and exporting. A restrictive mask such as `077` can make the Mac signature resources unreadable to other users and cause upload error 90255.

```sh
(
umask 022
mkdir -p -m 700 .build/distribution
for platform in iOS macOS; do
  xcodebuild -jobs 2 -project AeroBoard.xcodeproj -scheme AeroBoard \
    -configuration Release -destination "generic/platform=$platform" \
    -derivedDataPath ".build/apple/StoreArchives-$platform" \
    -archivePath "$PWD/.build/distribution/AeroBoard-$platform.xcarchive" \
    "DEVELOPMENT_TEAM=$TEAM_ID" CODE_SIGN_STYLE=Automatic archive
done
)
```

5. Validate and distribute through Organizer with App Store Connect signing. Use a fresh build number for a new binary. The [internal group](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/) uses manual distribution. Add each processed build separately. On devices, test a free guest joining a Mac before buying. Then verify a [TestFlight sandbox purchase](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testing-subscriptions-and-in-app-purchases-in-testflight/), restore on a second device, relaunch offline, refund, approval and guest reconnect. Keep the Mac free even with a different Apple Account. Check clean installs, a migrated Mac library, iPad rotation and three- and four-device groups. Airplane-mode claims need the physical verification described in [validation](validation.md).
6. Capture current gameplay at [accepted display sizes](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/), including large iPhone, 13-inch iPad and Mac. Use a separate [review screenshot](https://developer.apple.com/help/app-store-connect/reference/in-app-purchases-and-subscriptions/in-app-purchase-information/) showing the purchase item and price. Keep temporary names, pairing codes, personal data and test-only indicators out of public screenshots.
7. Verify support and privacy URLs without signing in. Submit the [first purchase with the mobile version](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-in-app-purchase). Uploading, submitting for review and releasing to the public are separate actions.
