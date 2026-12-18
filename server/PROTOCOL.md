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
| `color` | `h` 0-360, `s` 0-1, `v` 0-1 | The player's calibrated colour. Lobby only. |
| `start` | | Host only. Needs both teams and every colour scanned. Also starts a rematch. |
| `fire` | | Ask for a pulse. Answered with `fired` or `denied`. |
| `hit` | `pulseId`, `targetId`, `confidence` 0-1 | Claim that a pulse hit someone. |
| `reload` | | Start a reload early. |
| `leave` | | Leave the room. |
| `ping` | `at` (optional) | Answered with `pong`. |

## Server to phone

| `t` | Fields |
| --- | --- |
| `welcome` | `code`, `playerId`, `token` (keep the token secret; it is used to `resume`) |
| `state` | `room`: code, hostId, phase (`lobby`, `playing`, `ended`), timeLeftMs, score, rules, players |
| `started` | |
| `fired` | `pulseId` |
| `tagged` | `shooterId`, `targetId`, `frozen`, `targetShield` |
| `ended` | `score` |
| `denied` | `action`, `reason` |
| `error` | `reason` |

## Rules the server enforces

- A hit must name the shooter's own pulse, at most 1.5 s old, used once.
- 10 pulses a magazine, 0.4 s between pulses, 2 s reload.
- No hits on yourself, your own team, or a frozen player.
- Claims under 0.6 confidence are refused.
- 25 damage a hit; at 0 shield a player is frozen for 10 s, then comes back full.
- More than 30 messages a second from one phone are dropped.
- A player with over 90% hits across 20+ pulses is marked `suspect` in the state.
