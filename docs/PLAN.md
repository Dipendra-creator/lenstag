# LensTag game plan

## The idea and core loop

LensTag is a real-world team tag game: friends point their phones at each other,
and the phone's camera decides whether a "pulse" tagged someone. It's a neon,
sci-fi energy game rather than a gun game, so it suits families, schools and parks.

1. **Make a room:** the host gets a 4-letter code; 2 to 8 friends join with it.
2. **Pick a colour:** every player wears one bright item (T-shirt, bib or armband)
   in a colour nobody else has; the app scans it once in today's light.
3. **Teams:** Red side and Blue side. Free-for-all comes later.
4. **Play:** a 5-minute round. Aim the centre ring at an opponent's chest and tap
   Pulse. Each tag takes 25 shield; at 0 you're frozen for 10 seconds.
5. **Ammo:** 10 pulses, 2-second reload, 0.4 seconds between pulses.
6. **End:** most tags wins; the end screen shows tags, accuracy and the MVP.

## How a hit is detected

1. Google ML Kit pose detection (free, offline, Android and iPhone) finds the
   shoulders and hips of the most prominent person in each frame.
2. The chest box is built from those four points and widened by 15%; the centre
   ring must be inside it, with each point at least 50% confident.
3. The app averages the colour under the ring and matches it to the closest
   calibrated player colour; nothing close means a miss.
4. The phone claims "pulse 37 hit Neha, confidence 0.82"; the server decides.

Colour works for up to about 8 players. Version 2 swaps colours for printed
marker badges for exact identity. Face recognition is ruled out for privacy.

## Multiplayer sync

- One WebSocket per phone to a small Node.js server; short JSON messages.
- `fire` is checked against ammo and fire rate, then a `hit` claim for that pulse
  is checked against the rules; the server broadcasts the full room state after
  every change and once a second during a round.
- For tests, run the server on a laptop on the same Wi-Fi as the phones.

## Anti-cheat basics

- Every hit must name the shooter's own pulse from the last 1.5 s, used once.
- Ammo, reload and fire rate are enforced on the server.
- No hits on yourself, your team, or frozen players; claims under 0.6 confidence dropped.
- Secret per-player token; players above 90% hits over 20 pulses are flagged.

## Safety and privacy

- "Area is clear" check before every round: open ground, no roads, water, stairs or traffic.
- Walk, don't run (motion-based warning planned for 1.1).
- Only registered colours score; never aim at people who aren't playing.
- Phones only: no toy guns or weapon-shaped props.
- Camera frames stay on the phone; only the hit claim goes to the server.
- 12+ by default, younger players with an adult; 5-minute rounds for heat and battery.

## MVP scope

| Version | Adds |
| --- | --- |
| MVP | Rooms, teams, colour calibration, pulse/ammo/reload, pose + colour hits, freeze, timer, scoreboard, vibration |
| 1.1 | Sounds, running warning, reconnect polish, cloud-hosted server, keep-screen-on |
| 2.0 | Marker badges, free-for-all, more than 8 players, target-side confirmation |
| Later | Power-ups and zones, spectators, highlight clips, accounts |

## Test plan

1. Laptop only: `npm test` and `npm run bots` in `server/`.
2. Two phones on the same Wi-Fi as the laptop: join, scan, tag, freeze, end screen.
3. 4 to 6 friends outdoors in daylight, three 5-minute rounds. Note wrong tags,
   missed clean aims and at what distance, colour mix-ups, lag, battery and heat,
   and whether people wanted another round. Tune for 2 to 10 metres.
