<div align="center">

<img src="docs/media/banner.svg" alt="LensTag: a real-world team tag game for phone cameras" width="100%">

<p>
  <img src="docs/media/badges/android.svg" alt="Android 7.0+">
  <img src="docs/media/badges/ios.svg" alt="iOS 15+">
  <img src="docs/media/badges/flutter.svg" alt="Flutter + ML Kit">
  <img src="docs/media/badges/server.svg" alt="Node 22 + WebSocket">
  <img src="docs/media/badges/players.svg" alt="2 to 8 players, two teams">
  <img src="docs/media/badges/status.svg" alt="status: prototype">
</p>

**LensTag** is a team tag game you play outside with real phones.<br>
Everyone wears one bright colour, splits into a Red side and a Blue side, and tags the other side
by putting the ring on their chest and tapping **PULSE**. The phone sees the player, a small
server referees every hit, and nobody needs a toy gun, a vest or any extra hardware.

[Features](#features) ·
[How it works](#how-it-works) ·
[Rules](#rules) ·
[Quick start](#quick-start) ·
[Playing](#playing) ·
[Safety](#play-safe) ·
[Project layout](#project-layout) ·
[Testing with friends](#testing-with-friends) ·
[Roadmap](#roadmap)

</div>

> [!NOTE]
> LensTag is an early prototype and a working name. The server and the app's maths are tested,
> but the app hasn't been played on real phones yet. [Testing with friends](#testing-with-friends)
> lists what to check first.

---

## Features

<table>
<tr>
<td width="33%" valign="top">
<img src="docs/media/icons/pose.svg" width="44" alt=""><br>
<b>Sees the player, not just a colour</b><br>
Google ML Kit pose detection finds the shoulders and hips of the person in view and builds a
chest box. A hit only counts when the ring sits inside it.
</td>
<td width="33%" valign="top">
<img src="docs/media/icons/colour.svg" width="44" alt=""><br>
<b>Knows who you hit</b><br>
Each player scans one bright item (a shirt, bib or armband) before the round. The colour under
the ring is matched to those scans, so the phone knows it was Neha and not Kabir.
</td>
<td width="33%" valign="top">
<img src="docs/media/icons/referee.svg" width="44" alt=""><br>
<b>A referee you can't argue with</b><br>
The phone only <i>claims</i> a hit. The server owns shields, ammo, tags and the clock, and
refuses anything that breaks the rules.
</td>
</tr>
<tr>
<td valign="top">
<img src="docs/media/icons/sync.svg" width="44" alt=""><br>
<b>Every phone sees the same game</b><br>
One WebSocket per phone on the same Wi-Fi. Tags reach every phone at once, the room state goes
out every second, and a phone that drops off rejoins with its secret token.
</td>
<td valign="top">
<img src="docs/media/icons/fairplay.svg" width="44" alt=""><br>
<b>Fair play built in</b><br>
Pulse ids last 1.5 seconds and work once, there's a gap between pulses and a reload, and the
results flag anyone hitting over 90% of their pulses.
</td>
<td valign="top">
<img src="docs/media/icons/privacy.svg" width="44" alt=""><br>
<b>The camera stays on the phone</b><br>
Frames are looked at on the phone and thrown away. No picture is saved or uploaded; the server
only ever sees names, colours and hit claims.
</td>
</tr>
<tr>
<td valign="top">
<img src="docs/media/icons/rounds.svg" width="44" alt=""><br>
<b>Quick rounds</b><br>
Five-minute rounds, a 4-letter room code, and <b>Play again</b> straight from the results
screen. The results show the score, the MVP and everyone's accuracy.
</td>
<td valign="top">
<img src="docs/media/icons/safety.svg" width="44" alt=""><br>
<b>Safety first</b><br>
Before starting from the lobby, the host ticks a short safety check: open ground, walk don't
run, and only aim at people who are playing. Phones only, no weapon-shaped props.
</td>
<td valign="top">
<img src="docs/media/icons/phones.svg" width="44" alt=""><br>
<b>One codebase, both phones</b><br>
The app is Flutter, so Android and iPhone share every screen and every line of game code. The
server is a small Node.js program that runs on any laptop.
</td>
</tr>
</table>

---

## How it works

### A pulse becomes a tag

<img src="docs/media/how-a-hit-works.svg" alt="Five steps from a camera frame to a tag: camera frame, find the body, read the colour, score it, referee decides" width="100%">

1. **Camera frame.** The back camera streams frames to the app (`TargetScanner`).
2. **Find the body.** ML Kit pose detection (stream mode) returns body landmarks. The shoulders
   and hips, when each is at least 50% likely, make a chest box that is grown by 15%.
3. **Read the colour.** The app averages the colour of a small patch at the centre of the frame,
   right under the ring, and compares its hue with every opponent's scanned colour (within 28°).
4. **Score it.** Confidence is half "how well the ring sits on the chest" and half "how well the
   colour matches". Under 0.6, the phone doesn't send a claim.
5. **Referee decides.** When you tap **PULSE** the phone asks the server for a pulse id, then
   sends `hit` with that id, the target and the confidence. The server checks the
   [rules](#rules), takes 25 shield and sends `tagged` to every phone.

### The phones stay in sync

<img src="docs/media/sync.svg" alt="Four phones connected to the referee server: fire, fired, hit, tagged sent to every phone, and the room state every second" width="100%">

All messages are small JSON objects with a `t` field. The full list is in
[server/PROTOCOL.md](server/PROTOCOL.md).

### A round, start to finish

<img src="docs/media/round.svg" alt="Lobby, scan colours, safety check, a five-minute round and results; shield drops 25 a tag and freezes at 0; ammo is 10 pulses with a 2-second reload" width="100%">

---

## Rules

| | |
|---|---|
| Teams | Red side vs Blue side, 2 to 8 players, balanced as people join |
| Round | 5 minutes; the side with more tags wins |
| Shield | 100; each tag takes 25 |
| Frozen | At 0 shield a player is frozen for 10 s, then comes back with a full shield |
| Ammo | 10 pulses a magazine, at least 0.4 s apart, 2 s reload |
| A hit counts when | it uses your own pulse id, at most 1.5 s old, once; the target is on the other side and not frozen; confidence is at least 0.6 |
| Colours | Too dull, or within 25° of another player's hue, is refused at scan time |
| Fair play | Over 90% hits across 20+ pulses is flagged in the results; more than 30 messages a second from one phone are dropped |

All of these live in `DEFAULT_RULES` in [server/src/game.ts](server/src/game.ts).

---

## Quick start

### 1. Run the server

Any computer with **Node.js 20+** on the same Wi-Fi as the phones.

```bash
cd server
npm install
npm test          # 14 tests: rules, rooms, hits, freezes, reconnects
npm run bots      # watch a 15-second match between 4 bot players
npm run dev       # start the real server on port 8080
```

On start it prints addresses like `ws://192.168.1.23:8080`. Use `PORT` to change the port and
`ROUND_MS=60000` for 1-minute rounds while testing.

### 2. Run the app on Android

Install [Flutter](https://docs.flutter.dev/get-started/install) (stable) and Android Studio with
the Android SDK, turn on USB debugging on the phone, then:

```bash
cd app
flutter pub get
flutter test      # 12 tests for the colour, aim and frame maths
flutter run       # with the phone plugged in
```

The pose model needs a real camera; it doesn't work with an emulator's fake one.

### 3. Run the app on iPhone

Building for iPhone needs a Mac with **Xcode 15.3 or newer**. Minimum iOS is 15.0. The ML Kit
plugin uses Swift Package Manager and needs two one-time steps in Xcode:

1. **Runner → Build Settings → Other Linker Flags:** add `-ObjC` and `-all_load`.
2. **Runner → Build Phases → Copy Bundle Resources:** add the ML Kit pose resource bundles
   (`MLKitPoseDetectionFastResources.bundle`, `MLKitPoseDetectionAccurateResources.bundle`,
   `MLKitPoseDetectionCommonResources.bundle`, `MLKitXenoResources.bundle`) from the
   `d-date/google-mlkit-swiftpm` 9.0.3 release.

Then `flutter run` with the iPhone connected.

---

## Playing

1. One player taps **Host a room** and reads out the 4-letter code. Everyone else enters the
   server address once, then the code, and taps **Join**.
2. Everyone wears one bright item in a colour nobody else has, taps **Scan my colour** and fills
   the square with it from about one step away.
3. Switch sides if you need to. The host taps **Start round** and ticks the safety check.
4. Aim the ring at an opponent's chest and tap **PULSE**. The phone buzzes on a tag. Four tags
   freeze a player for 10 seconds.
5. When the clock runs out, the results show the score, the MVP and everyone's accuracy.
   The host can tap **Play again**.

## Play safe

- Open ground only: no roads, water, stairs or traffic.
- Walk, never run, while looking at your screen.
- Only aim at people who are playing.
- Phones only. No toy guns or weapon-shaped props.

The same list is on the home screen.

---

## Project layout

```
app/                   Flutter app for Android and iPhone
  lib/vision/          colour maths, chest box, frame sampling, TargetScanner (camera + ML Kit)
  lib/net/             GameClient (WebSocket, auto-rejoin) and room models
  lib/screens/         home, lobby and results, colour scan, game view
  test/                12 tests for the vision maths
server/                Node.js + TypeScript referee
  src/game.ts          rooms and rules, with an injectable clock
  src/server.ts        WebSocket server, flood guard, ticker
  src/bots.ts          a 4-bot demo match
  test/                14 tests
  PROTOCOL.md          every message, both ways
docs/
  PLAN.md              the game plan: core loop, anti-cheat, safety, MVP, test plan
  media/               the pictures in this README
```

## Testing with friends

Things to check the first time it runs on real phones:

- **Android speed.** Frames arrive as YUV_420_888 and are packed to NV21 in Dart. If the fps
  counter on the game screen is under about 10, lower the camera resolution or move that step to
  native code.
- **iPhone orientation.** ML Kit reads frames without rotation on iOS. If bodies aren't found
  with the phone upright, set the image orientation in `lib/vision/target_scanner.dart`.
- **Colours outdoors.** The hue window in `matchColor` (`lib/vision/color_math.dart`) will need
  tuning with real shirts in sunlight and shade.
- **Range.** Note the distance where tags stop working, and whether two people overlapping
  ever gives the wrong name.

[docs/PLAN.md](docs/PLAN.md) has the full test plan.

## Roadmap

- First play test with 4 to 6 friends, then tune the colour and pose thresholds.
- Hosted rooms so people don't need a laptop on the same Wi-Fi.
- Sound, a tag feed and short replays of your best tag.
- More modes, such as capture the flag and free-for-all.
