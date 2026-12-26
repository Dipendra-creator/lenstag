# LensTag server protocol

One WebSocket per phone. Every message is a JSON object with a `t` field.
The server is the referee: it owns shields, ammo, tags and the clock.

## Phone to server

| `t` | Fields | Notes |
| --- | --- | --- |
| `create` | `name` | Host a new room. Answered with `welcome`. |
| `join` | `code`, `name` | Join a room in its lobby. |
| `resume` | `code`, `playerId`, `token` | Rejoin after a dropped connection. |
| `team` | `team` (`red` or `blue`) | Lobby only. |
| `color` | `h` 0-360, `s` 0-1, `v` 0-1 | The player's calibrated colour. Lobby only. (Wi-Fi games hosted by a phone also take `looks`, and `for`: the id of the player who was scanned, when their room state says `scanOthers`. This server never gets either.) |
| `start` | | Host only. Needs both teams and every colour scanned. Also starts a rematch. |
| `fire` | `seq` (optional whole number) | Ask for a shot with the gun in hand. Answered with `fired` or `denied`, each carrying the same `seq`, so several shots can be in flight. |
| `hit` | `pulseId`, `targetId`, `confidence` 0-1, `part` (`body` or `head`, default `body`) | Claim that a shot hit someone. |
| `weapon` | `weapon` (`viper`, `hornet`, `falcon` or `longbow`) | Change guns. Takes `switchMs`; cancels a reload. |
| `reload` | | Reload the gun in hand from the spare rounds of its calibre. |
| `leave` | | Leave the room. |
| `ping` | `at` (optional) | Answered with `pong`. |

## Server to phone

| `t` | Fields |
| --- | --- |
| `welcome` | `code`, `playerId`, `token` (keep the token secret; it is used to `resume`) |
| `state` | `room`: code, hostId, phase (`lobby`, `playing`, `ended`), timeLeftMs, score, rules (shieldMax, minConfidence, freezeMs, `weapons`: every gun's numbers), players (each with `weapon`, `mags` per gun, `reserve` per calibre, `reloadMs`, `switchMs`, `headshots` and the counts) |
| `started` | |
| `fired` | `pulseId`, `weapon`, `seq` |
| `tagged` | `shooterId`, `targetId`, `weapon`, `part`, `damage`, `frozen`, `targetShield` |
| `ended` | `score` |
| `denied` | `action`, `reason` |
| `error` | `reason` |

## Rules the server enforces

- A hit must name the shooter's own shot, at most 1.5 s old, used once. Its damage is that of the gun that fired it.
- Each gun has its own magazine, gap between shots (60% of it is allowed, for Wi-Fi jitter) and reload; see `src/weapons.ts`. Spare rounds are per calibre. An empty magazine starts a reload by itself if there are spares.
- Changing guns takes 0.45 s; no shots meanwhile.
- No hits on yourself, your own team, or a frozen player.
- Claims under 0.6 confidence are refused.
- Damage by gun: Viper 18, Hornet 12, Falcon 22, Longbow 65; a headshot multiplies it (×2, ×1.5, ×1.75, ×2). At 0 shield a player is frozen for 10 s, then comes back with a full shield and a full load of ammo.
- More than 30 messages a second from one phone are dropped.
- A player with over 90% hits across 20+ pulses is marked `suspect` in the state.
