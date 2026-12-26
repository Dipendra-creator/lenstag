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
Everyone scans themselves once, splits into a Red side and a Blue side, picks from four
on-screen guns, and tags the other side by putting the ring on them and pressing **FIRE**.
Hit the head for extra damage. The phone sees the player, a referee checks every shot, and
nobody needs a toy gun, a vest or any extra hardware. You play with the phone held sideways.
On one Wi-Fi, the phones find each other by themselves and one of them runs the game, so no
computer or server is needed.
Alone? **Practice** puts bots around you on your own phone: turn to find them, and they shoot
back, so guns, damage, freezing, the radar and the results can all be tried without a second phone.

[Download APK](#download-the-apk) ·
[Features](#features) ·
[Guns](#guns) ·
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

<p align="center">
  <img src="docs/media/screens/hud-falcon.png" alt="The game screen held sideways, seen from behind the Falcon rifle: its barrel points at the ring in the middle and fires with a muzzle flash; shield and score at the top, four gun slots on the left, ammo count, SCOPE, reload and FIRE buttons on the right" width="100%">
</p>
<p align="center">
  <img src="docs/media/screens/hud-hornet.png" alt="Scoped in with the Hornet SMG: looking down the gun's red-dot sight at the middle of the screen" width="49%">
  <img src="docs/media/screens/hud-longbow-scope.png" alt="Scoped in with the Longbow sniper: a round scope with crosshairs fills the screen" width="49%">
</p>

## Download the APK

Android test builds are on the [Releases](../../releases) page.

1. On your Android phone, open the newest release and download `lenstag-vX.Y.Z.apk`.
2. Open the file. Android asks whether to allow installs from your browser or file app; allow it
   for this one install.
3. Get everyone on the same Wi-Fi (or one phone's hotspot), open LensTag, enter a name and tap
   **Play on this Wi-Fi**. See [Playing](#playing).

Each build is signed with a fresh test key, so if an update won't install over an older LensTag,
uninstall the old one first. A new build is made by
[`.github/workflows/android-apk.yml`](.github/workflows/android-apk.yml) whenever a `v*` tag is
pushed, or by hand from the Actions tab (**Android APK → Run workflow**).

iPhone and iPad builds need a Mac with Xcode and an Apple developer account, so there is no
download for them yet.

---

## Features

<table>
<tr>
<td width="33%" valign="top">
<img src="docs/media/icons/pose.svg" width="44" alt=""><br>
<b>Sees the player, not just a colour</b><br>
The phone finds every person in view, from the front, side or back and even half hidden, and works
out which pixels are them. A hit counts anywhere on the body, head to feet. A wall, or the gap
beside someone, does nothing.
</td>
<td width="33%" valign="top">
<img src="docs/media/icons/colour.svg" width="44" alt=""><br>
<b>Knows who you hit</b><br>
Each player taps **Scan me** once, or a friend picks their name and scans them. On Wi-Fi the phone
learns the colours of their hair, face and clothes, so two people in the same white shirt are
still told apart. Only colour counts are shared, between the game phones, and only for that game.
</td>
<td width="33%" valign="top">
<img src="docs/media/icons/referee.svg" width="44" alt=""><br>
<b>A referee you can't argue with</b><br>
The phone only <i>claims</i> a hit. The server owns shields, every gun's ammo, fire rate and
reload, tags and the clock, and refuses anything that breaks the rules.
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
Shot ids last 1.5 seconds and work once, each gun has a set fire rate, magazine and reload, and
the results flag anyone hitting over 90% of their shots.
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

## Guns

<img src="docs/media/guns.png" alt="The four guns: Viper P9 pistol in green, Hornet SMG in pink, Falcon AR rifle in cyan and Longbow sniper in amber" width="100%">

Everyone starts each life with all four. Tap a slot on the left to change guns; the trigger is on
the right. Automatic guns keep firing while you hold **FIRE**.

| Gun | Type | Calibre | Body | Head | Magazine | Fire rate | Reload |
|---|---|---|---|---|---|---|---|
| **Viper P9** | Pistol | 9mm | 18 | 36 | 12 | 1 per 0.22 s | 1.4 s |
| **Hornet SMG** | SMG, auto | 9mm | 12 | 18 | 30 | 1 per 0.09 s | 1.9 s |
| **Falcon AR** | Rifle, auto | 5.56mm | 22 | 39 | 30 | 1 per 0.13 s | 2.3 s |
| **Longbow** | Sniper | 7.62mm | 65 | 130 | 5 | 1 per 1.3 s | 3.0 s |

- **Ammo is limited.** Spare rounds are shared by calibre: 90 × 9mm (Viper and Hornet), 90 ×
  5.56mm and 15 × 7.62mm. When they run out, change guns. You get a full load back after being
  frozen.
- **Headshots.** With the ring on someone's head the label says **HEAD**, the hit marker turns red
  and the damage goes up.
- **Seen from behind.** You hold each gun in first person: the barrel points at the ring in the
  middle, so the shot goes where the gun is aimed.
- **Scope in and out.** Tap **SCOPE** to look down the sights and zoom the camera (Viper iron
  sights 1.25×, Hornet red dot 1.5×, Falcon holo sight 2×, Longbow sniper scope 4×), and **OUT**
  to go back. Reloading or changing guns takes you out of the scope.
- **Feel.** Each gun kicks back with its own recoil, muzzle flash and sound, throws out a spent
  case, dips while reloading and drops out of view when you change guns. Hits give a marker, a
  damage number and a buzz; getting hit flashes the edges red.
- **Sideways.** The game always runs in landscape. Turn the phone over mid-game and the screen
  flips with it; it never goes upright.

The gun pictures (`app/assets/guns/`) and sound effects (`app/assets/sounds/`) were drawn and
synthesised for LensTag; no outside artwork or recordings are used.

---

## How it works

### A shot becomes a tag

<img src="docs/media/how-a-hit-works.svg" alt="Five steps from a camera frame to a tag: camera frame, find the body, read the colour, score it, referee decides" width="100%">

1. **Camera picture.** LensTag's own camera code
   ([`CameraEngine.kt`](app/android/app/src/main/kotlin/com/lenstag/lenstag/CameraEngine.kt)) shows
   the picture and looks at it up to 12 times a second, less often when the phone gets hot. If
   pictures stop coming, it starts the camera again by itself.
2. **Find the people.** EfficientDet-Lite0 draws a box around each person and a small segmentation
   model marks which pixels are their body
   ([`PeopleFinder.kt`](app/android/app/src/main/kotlin/com/lenstag/lenstag/PeopleFinder.kt)). Every
   other look is a close-up of the middle, so players far away are found too.
3. **Know who it is.** The colours of their hair, face, shirt and legs are compared with every
   player's scan ([`tracker.dart`](app/lib/vision/tracker.dart)). Once recognised, a person stays
   locked to that player, with corner brackets and their name on screen.
4. **Judge the shot.** It counts when the ring was on an opponent's body in the pictures from just
   before to just after the trigger, so a slower phone gets the same chance.
5. **Referee decides.** When you press **FIRE** the phone asks the server for a shot id, then
   sends `hit` with that id, the target, `head` or `body`, and the confidence. The server checks
   the [rules](#rules), takes the gun's damage and sends `tagged` to every phone.

### The phones stay in sync

<img src="docs/media/sync.svg" alt="Four phones connected to the referee server: fire, fired, hit, tagged sent to every phone, and the room state every second" width="100%">

All messages are small JSON objects with a `t` field. The full list is in
[server/PROTOCOL.md](server/PROTOCOL.md).

### A round, start to finish

<img src="docs/media/round.svg" alt="Lobby, scan colours, safety check, a five-minute round and results; each hit takes the gun's damage from the shield, which freezes at 0; each gun has its own magazine, fire rate and reload" width="100%">

---

### Playing on one Wi-Fi, with no server

<img src="docs/media/wifi.svg" alt="Three phones on one Wi-Fi: the host phone sends a beacon every second, the others hear it, connect to the host phone and land in its lobby; the host phone runs the referee" width="100%">

- **Finding each other.** A phone hosting a game sends a small UDP broadcast (a beacon) on port
  47801 about once a second: the room code, the port, the host's name and the player count. A
  phone that is looking listens for beacons and also sends a probe that hosts answer at once.
  Android drops broadcasts to save battery, so the app holds a Wi-Fi multicast lock only while it
  looks for or hosts a game.
- **One lobby.** **Play on this Wi-Fi** joins the open game it hears. If it hears none within
  about two seconds, that phone hosts. If two phones start hosting at the same moment, the one
  with fewer players (or the newer one) moves itself into the other's lobby. With **Join Wi-Fi
  games by myself** on, opening the app goes straight into a lobby being hosted on that Wi-Fi.
- **The host phone is the referee.** [`app/lib/local/referee.dart`](app/lib/local/referee.dart)
  is a port of the server's rules, and [`local_server.dart`](app/lib/local/local_server.dart)
  speaks the same WebSocket messages on port 47800, so the rest of the app can't tell a phone
  from the Node server. If the host closes LensTag, the game ends for everyone.
- **When the Wi-Fi gets in the way.** Guest and office Wi-Fi often stop devices from seeing each
  other ("client" or "AP isolation"). The app then says it found a game but couldn't connect, or
  the host sees nobody arrive. A phone hotspot always works: one phone turns it on and everyone
  joins it. The host's lobby also shows its address, which another phone can type under **Play
  through a server instead**.

---

## Rules

| | |
|---|---|
| Teams | Red side vs Blue side, 2 to 8 players, balanced as people join |
| Round | 5 minutes; the side with more tags wins |
| Shield | 100; each hit takes the damage of the gun that fired, more on the head ([Guns](#guns)) |
| Frozen | At 0 shield a player is frozen for 10 s, then comes back with a full shield and a full load of ammo |
| Guns | Each gun's magazine, fire rate (with a little slack for Wi-Fi) and reload are enforced by the server; changing guns takes 0.45 s and cancels a reload |
| A hit counts when | it uses your own shot id, at most 1.5 s old, once; the target is on the other side and not frozen; confidence is at least 0.6 |
| Scans | Wi-Fi games: any clothes, matched by hair, face and clothes colours. Online games: one bright colour; too dull, or within 25° of another player's hue, is refused |
| Enemy radar | A rough hot/cold hint from Bluetooth signal strength between game phones; never a distance or direction |
| Fair play | Over 90% hits across 20+ shots is flagged in the results; more than 30 messages a second from one phone are dropped |

The rules live in `DEFAULT_RULES` in [server/src/game.ts](server/src/game.ts) and the guns in
[server/src/weapons.ts](server/src/weapons.ts).

---

## Quick start

### 1. Run the server (optional)

Phones on one Wi-Fi don't need it ([Playing on one Wi-Fi](#playing-on-one-wi-fi-with-no-server)).
Run it for phones on different networks, or to watch bot matches. Any computer with
**Node.js 20+** works.

```bash
cd server
npm install
npm test          # 18 tests: guns, ammo, headshots, rooms, freezes, reconnects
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
flutter test      # whole-body hits, who was hit, scanning a friend, guns, Wi-Fi play, practice
flutter run       # with the phone plugged in
```

Finding people needs a real camera; an emulator's fake one has nobody in it.

### 3. Run the app on iPhone

Not tried on an iPhone yet. There the app uses the camera plugin and ML Kit's pose model, which
sees one person at a time.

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

1. Everyone joins the same Wi-Fi (or one phone's hotspot), opens LensTag, enters a name and taps
   **Play on this Wi-Fi**. The first phone hosts and everyone else lands in its lobby. Keep
   LensTag open on the host phone: it runs the game. On different networks, tap **Play online**:
   one player taps **Host a new room** and reads out the 4-letter code, and everyone else enters
   the code and taps **Join**. It uses the LensTag server at `wss://lenstag.revvlabs.tech`.
2. Everyone taps **Scan me** and holds the phone out until the bar fills (or **Scan a friend**,
   head to knees). Online games need one bright shirt or band each.
3. Switch sides if you need to. The host taps **Start round** and ticks the safety check.
4. Hold the phone sideways. Put the ring on an opponent and press **FIRE** (hold it for the
   Hornet and Falcon). Aim for the head for more damage. Tap **SCOPE** to zoom in and **OUT** to
   zoom back. Change guns with the slots on the left and reload with the button beside **FIRE**. At 0 shield a player is frozen for 10 seconds.
5. When the clock runs out, the results show the score, the MVP and everyone's accuracy.

To practise alone, pick **Practice** on the first screen, choose 1 to 4 bots and a difficulty, and
tap **Deploy**. The bots stand around you; turn with the phone (or drag the screen) to find them.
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
  lib/vision/          people in view, who they are, the shot judge, TargetScanner (the camera)
  lib/net/             GameClient (WebSocket, auto-rejoin) and room models
  lib/local/           Wi-Fi play: beacons, the referee and game server that run on the host phone
  lib/game/            gun specs and art settings, sound effects
  lib/widgets/         the animated gun (recoil, flash, cases), camera view
  lib/screens/         home, lobby and results, colour scan, game view
  assets/              gun pictures and sound effects, made for LensTag
  test/                what a hit is, scans, guns, Wi-Fi play, practice
  android/.../kotlin/  the camera and the person finder
server/                Node.js + TypeScript referee
  src/game.ts          rooms and rules, with an injectable clock
  src/weapons.ts       the four guns and their calibres
  src/server.ts        WebSocket server, flood guard, ticker
  src/bots.ts          a 4-bot demo match
  test/                18 tests
  PROTOCOL.md          every message, both ways
.github/workflows/     android-apk.yml builds the APK and puts it on a release
docs/
  PLAN.md              the game plan: core loop, anti-cheat, safety, MVP, test plan
  media/               the pictures in this README
```

## Testing with friends

Things to check the first time it runs on real phones:

- **A long round.** Play five minutes with a lot of automatic fire. The picture should never stay
  still. If it does, note whether it came back by itself, then hold the round arrow button beside
  the shield bar to copy the camera log.
- **Scans.** Scan yourself, then pick a friend's name and scan them. The bar should fill within a
  few seconds, and the screen says what to do when it doesn't.
- **Hits.** Brackets with the right name should sit on the scanned player. Shoot the head, chest,
  arms and legs, near and across the field, then the wall beside them.
- **Sound and fire rate.** Hold **FIRE** with the Hornet for a full magazine and check the shots
  don't lag and the count matches.
- **Who was hit.** The limits in `PeopleTracker` (`app/lib/vision/tracker.dart`) were set on photos
  with made-up light changes, not on phones. Test two people in the same shirt, and sun and shade.
- **Enemy radar.** The signal-strength steps in `heatFor` (`lib/net/radar.dart`) need real
  phones; walls and pockets change Bluetooth a lot.
- **Range.** Note the distance where tags stop working, and whether two people overlapping
  ever gives the wrong name.
- **Wi-Fi play.** Check that three or more phones on home Wi-Fi all land in one lobby, then try a
  phone hotspot. Note how long finding takes, and what happens when the host's screen turns off.

[docs/PLAN.md](docs/PLAN.md) has the full test plan.

## Roadmap

- First play test with 4 to 6 friends, then tune the recognition limits.
- Hosted rooms for phones that aren't on the same Wi-Fi.
- Bonjour discovery for iPhone, which needs Apple's permission to send Wi-Fi broadcasts.
- Short replays of your best tag.
- More modes, such as capture the flag and free-for-all.

## Look and fonts

<p>
  <img src="docs/media/screens/1-home.png" width="49%" alt="Home: pick Wi-Fi match, online match or practice">
  <img src="docs/media/screens/2-lobby.png" width="49%" alt="Squad lobby with red and blue squads">
  <img src="docs/media/screens/4-practice-round.png" width="49%" alt="A practice round against a bot">
  <img src="docs/media/screens/5-results.png" width="49%" alt="Round results and scoreboard">
</p>


The look is our own: a made-up terrain map, a hex crest and cut-corner panels, drawn by
`app/tool/art/render_art_test.dart`. Fonts are Teko and Rajdhani, both free under the SIL Open
Font License (`app/assets/fonts/OFL-*.txt`).
