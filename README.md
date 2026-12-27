# AeroBoard

Three tabletop games for iPhone, iPad and Mac. Play solo, pass one device around or connect separate screens over local Wi-Fi. No game account or internet connection is needed to play.

[Get AeroBoard on the App Store](https://apps.apple.com/app/id6849515137) · [Help](SUPPORT.md) · [中文帮助](SUPPORT.md#中文帮助) · [Privacy](apple/Privacy.txt) · [隐私政策](Sources/AeroBoard/Privacy-zh-Hans.txt)

Requires iOS 17+, iPadOS 17+ or macOS 14+. AeroBoard follows your language preference for English or Simplified Chinese. You can mute the game in **Options → Sound effects**.

## Play

| Game | Players | Ways to play |
| --- | --- | --- |
| [Reversi](#reversi) | 1–2 | Play AI, Same device or Nearby |
| [Fleet Duel](#fleet-duel) | 2 | Nearby, one device per player |
| [AeroRoute](#aeroroute) | 2–4 | Same device or Nearby |

**One person can invite everyone.** Mac includes every mode for free. On iPhone and iPad, Reversi and joining any invitation are free. A one-time purchase lets you invite others to Fleet Duel and AeroRoute and start AeroRoute on one device. Guests can finish, reconnect and rematch with the same group.

To buy, select Fleet Duel or AeroRoute, then **Unlock both games → Buy once**. Buying or [restoring a purchase](SUPPORT.md#restore-a-purchase) requires an App Store connection.

### Play together

**Same device** and **Play AI** work without network permission. For separate devices, turn on Wi-Fi, open **Nearby** from any game and allow Local Network access.

The inviter chooses the game and a guest’s temporary name. A friend waiting in Reversi can accept AeroRoute. Check the invitation and compare **all 12 pairing characters** in person. Confirm on both screens only if they match. In AeroRoute, repeat for each guest, then check the group code and player count.

See [pairing help](SUPPORT.md#play-together-for-free) for older versions. [Router-free play in airplane mode](docs/validation.md#physical-checks) still needs physical testing.

### Reversi

Black starts. Choose a gold ring to trap opposing discs between yours. Every trapped line flips, including diagonals. A gold dot marks the last move. Passes are automatic. When neither side can move, the higher disc count wins. Equal scores mean a draw.

Player 1 on a shared board or the Nearby inviter takes Black. A rematch swaps colors. On iPad, **Face to face** shows scores at opposite ends when space allows. Solo players can choose Easy, Medium or Hard.

### Fleet Duel

In a wide window, **Targets** is on the left and **My fleet** on the right. In a narrow window, use the chart buttons.

On **My fleet**, hide straight ships of lengths 4, 3 and 2 on the 6×6 chart. Ships can touch but cannot overlap. Drag, rotate or shuffle them, then tap **Ready**. Once both fleets are locked, the inviter fires first.

Aim on **Targets** and tap **Fire**. Selecting a previous shot cancels your aim. A white dot means clear water, a red cross marks a hit and blue rings mean a ship is one square up, down, left or right, even if sunk. Turns alternate after every shot. Hit all nine ship squares to win. Both fleets are checked and revealed at the end. A rematch switches who fires first.

### AeroRoute

Start in Hong Kong. Tap a number to preview a route. Numbers count waiting passengers and a checkmark means everyone has a seat. Choose one flight or **Pass**. On a shared device, hand it over before the next player taps **Start turn**.

After everyone chooses, open **Standings** to see how airlines split fares and what each paid for airports. The highest score wins when nobody is waiting or everyone passes together. See [flight costs, competition and examples](docs/aeroroute.md).

### Mac controls

Use arrows and Return to place a disc, position a ship or aim. Escape goes back and ⌘R restarts or rematches when offered. In Fleet Duel press R to rotate, S to shuffle and Space to fire. In AeroRoute use ⌘L for routes, ⌘I for standings, ⌘Return to fly and ⌘P to pass.

## Resume a game

Games save automatically. **Resume** opens one unfinished game or lists up to three. Find older games, hidden saves and results under **Options → Manage saved games → Other saves**.

After a disconnect, open the same four-character game on every original device. Choose **Reconnect** if needed. In paused Nearby Reversi, **Continue vs AI → Create AI copy** starts a separate Medium game. Moves stay in that copy.

Keep saves private. They can contain your player key. See [recovery help](SUPPORT.md#recover-a-game) and [importing older Mac games](SUPPORT.md#missing-older-games-on-mac).

## Project

[Build from source and run tests](docs/validation.md) · [Nearby and saves](docs/nearby.md) · [Release checklist](docs/release.md)

The [Apache 2.0 license](LICENSE) covers the code. [Separate terms](RIGHTS.md) apply to the names, artwork and design PDF.
