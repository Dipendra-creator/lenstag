// LensTag game rules. Pure logic with an injectable clock, so it can be tested
// without sockets or timers. The server is the referee: phones only ask.

import { randomBytes, randomInt } from "node:crypto";
import {
  WEAPONS,
  WEAPON_ORDER,
  START_RESERVE,
  damageFor,
  isWeaponId,
  type Caliber,
  type WeaponId,
} from "./weapons.js";

export type Team = "red" | "blue";
export type Phase = "lobby" | "playing" | "ended";

export interface Rules {
  maxPlayers: number;
  shieldMax: number;
  freezeMs: number;
  /** Time after switching guns before the new one can fire. */
  switchMs: number;
  /**
   * Phones' messages bunch up on Wi-Fi, so two shots may arrive closer than the
   * gun's fire gap. A shot is refused only if it is closer than gap * slack.
   */
  fireGapSlack: number;
  roundMs: number;
  hitWindowMs: number;
  minConfidence: number;
  /** Hit rate above this over `suspectMinPulses` pulses gets flagged. */
  suspectHitRate: number;
  suspectMinPulses: number;
}

export const DEFAULT_RULES: Rules = {
  maxPlayers: 8,
  shieldMax: 100,
  freezeMs: 10_000,
  switchMs: 450,
  fireGapSlack: 0.6,
  roundMs: 5 * 60_000,
  hitWindowMs: 1_500,
  minConfidence: 0.6,
  suspectHitRate: 0.9,
  suspectMinPulses: 20,
};

/** A calibrated shirt / armband colour in HSV: h 0-360, s and v 0-1. */
export interface Hsv {
  h: number;
  s: number;
  v: number;
}

export interface Player {
  id: string;
  token: string;
  name: string;
  team: Team;
  color: Hsv | null;
  connected: boolean;
  shield: number;
  frozenUntil: number;
  weapon: WeaponId;
  /** Rounds in each gun's magazine. */
  mags: Record<WeaponId, number>;
  /** Spare rounds by calibre. */
  reserve: Record<Caliber, number>;
  reloadUntil: number;
  switchUntil: number;
  lastFireAt: number;
  pulses: number;
  hits: number;
  headshots: number;
  tags: number;
  frozenCount: number;
}

interface Pulse {
  id: number;
  shooterId: string;
  weapon: WeaponId;
  at: number;
  used: boolean;
}

export interface Room {
  code: string;
  hostId: string;
  phase: Phase;
  players: Map<string, Player>;
  pulses: Map<number, Pulse>;
  nextPulseId: number;
  startedAt: number;
  endsAt: number;
  score: Record<Team, number>;
  createdAt: number;
}

export type Fail = { ok: false; reason: string };
export type Ok<T> = { ok: true } & T;
export type Result<T = {}> = Ok<T> | Fail;

const fail = (reason: string): Fail => ({ ok: false, reason });

/** Letters that are hard to mix up when read aloud or typed. */
const CODE_LETTERS = "ABCDEFGHJKMNPQRSTUVWXYZ";

export type BodyPart = "body" | "head";

export interface HitEvent {
  shooterId: string;
  targetId: string;
  weapon: WeaponId;
  part: BodyPart;
  damage: number;
  frozen: boolean;
  targetShield: number;
}

function freshLoadout() {
  const mags = {} as Record<WeaponId, number>;
  for (const id of WEAPON_ORDER) mags[id] = WEAPONS[id].magSize;
  return { weapon: "falcon" as WeaponId, mags, reserve: { ...START_RESERVE } };
}

export class Game {
  readonly rooms = new Map<string, Room>();

  constructor(
    readonly rules: Rules = DEFAULT_RULES,
    private readonly now: () => number = Date.now,
  ) {}

  // ---------- rooms and players ----------

  createRoom(name: string): Result<{ room: Room; player: Player }> {
    const clean = cleanName(name);
    if (!clean) return fail("bad_name");
    const code = this.newCode();
    const room: Room = {
      code,
      hostId: "",
      phase: "lobby",
      players: new Map(),
      pulses: new Map(),
      nextPulseId: 1,
      startedAt: 0,
      endsAt: 0,
      score: { red: 0, blue: 0 },
      createdAt: this.now(),
    };
    const player = this.newPlayer(clean, "red");
    room.hostId = player.id;
    room.players.set(player.id, player);
    this.rooms.set(code, room);
    return { ok: true, room, player };
  }

  joinRoom(code: string, name: string): Result<{ room: Room; player: Player }> {
    const room = this.rooms.get(code.toUpperCase());
    if (!room) return fail("no_such_room");
    if (room.phase !== "lobby") return fail("match_running");
    if (room.players.size >= this.rules.maxPlayers) return fail("room_full");
    const clean = cleanName(name);
    if (!clean) return fail("bad_name");
    if ([...room.players.values()].some((p) => p.name.toLowerCase() === clean.toLowerCase())) {
      return fail("name_taken");
    }
    // Fill the smaller team first.
    const reds = [...room.players.values()].filter((p) => p.team === "red").length;
    const team: Team = reds <= room.players.size - reds ? "red" : "blue";
    const player = this.newPlayer(clean, team);
    room.players.set(player.id, player);
    return { ok: true, room, player };
  }

  /** Reconnect with the secret token handed out at join. */
  resume(code: string, playerId: string, token: string): Result<{ room: Room; player: Player }> {
    const room = this.rooms.get(code.toUpperCase());
    const player = room?.players.get(playerId);
    if (!room || !player || player.token !== token) return fail("bad_token");
    player.connected = true;
    return { ok: true, room, player };
  }

  leave(room: Room, playerId: string): void {
    const player = room.players.get(playerId);
    if (!player) return;
    if (room.phase === "lobby") {
      room.players.delete(playerId);
      if (room.hostId === playerId) {
        const next = room.players.keys().next();
        if (next.done) this.rooms.delete(room.code);
        else room.hostId = next.value;
      }
    } else {
      player.connected = false;
    }
  }

  setTeam(room: Room, playerId: string, team: Team): Result {
    if (room.phase !== "lobby") return fail("match_running");
    const player = room.players.get(playerId);
    if (!player) return fail("not_in_room");
    player.team = team;
    return { ok: true };
  }

  setColor(room: Room, playerId: string, color: Hsv): Result {
    if (room.phase !== "lobby") return fail("match_running");
    const player = room.players.get(playerId);
    if (!player) return fail("not_in_room");
    if (!validHsv(color)) return fail("bad_color");
    if (color.s < 0.25 || color.v < 0.2) return fail("color_too_dull");
    for (const other of room.players.values()) {
      if (other.id !== playerId && other.color && hueDistance(other.color.h, color.h) < 25) {
        return fail("color_too_close");
      }
    }
    player.color = { h: round1(color.h), s: round2(color.s), v: round2(color.v) };
    return { ok: true };
  }

  start(room: Room, playerId: string, roundMs = this.rules.roundMs): Result {
    if (playerId !== room.hostId) return fail("not_host");
    if (room.phase === "playing") return fail("match_running");
    const players = [...room.players.values()];
    if (!players.some((p) => p.team === "red") || !players.some((p) => p.team === "blue")) {
      return fail("need_both_teams");
    }
    if (players.some((p) => !p.color)) return fail("colors_missing");
    const t = this.now();
    room.phase = "playing";
    room.startedAt = t;
    room.endsAt = t + roundMs;
    room.score = { red: 0, blue: 0 };
    room.pulses.clear();
    for (const p of players) {
      Object.assign(p, {
        shield: this.rules.shieldMax,
        frozenUntil: 0,
        ...freshLoadout(),
        reloadUntil: 0,
        switchUntil: 0,
        lastFireAt: 0,
        pulses: 0,
        hits: 0,
        headshots: 0,
        tags: 0,
        frozenCount: 0,
      });
    }
    return { ok: true };
  }

  // ---------- the round ----------

  fire(room: Room, playerId: string): Result<{ pulseId: number; weapon: WeaponId }> {
    const t = this.now();
    if (this.tick(room)) return fail("match_over");
    if (room.phase !== "playing") return fail("not_playing");
    const p = room.players.get(playerId);
    if (!p) return fail("not_in_room");
    this.refresh(p, t);
    if (p.frozenUntil > t) return fail("frozen");
    if (p.switchUntil > t) return fail("switching");
    if (p.reloadUntil > t) return fail("reloading");
    const gun = WEAPONS[p.weapon];
    if (p.mags[p.weapon] <= 0) {
      // Pulling the trigger on an empty gun starts a reload if there are spares.
      if (p.reserve[gun.caliber] > 0) p.reloadUntil = t + gun.reloadMs;
      return fail("empty");
    }
    if (p.lastFireAt && t - p.lastFireAt < gun.fireGapMs * this.rules.fireGapSlack) {
      return fail("too_fast");
    }
    p.mags[p.weapon] -= 1;
    p.lastFireAt = t;
    p.pulses += 1;
    if (p.mags[p.weapon] === 0 && p.reserve[gun.caliber] > 0) p.reloadUntil = t + gun.reloadMs;
    const id = room.nextPulseId++;
    room.pulses.set(id, { id, shooterId: playerId, weapon: p.weapon, at: t, used: false });
    this.prunePulses(room, t);
    return { ok: true, pulseId: id, weapon: p.weapon };
  }

  reload(room: Room, playerId: string): Result {
    const t = this.now();
    const p = room.players.get(playerId);
    if (!p || room.phase !== "playing") return fail("not_playing");
    this.refresh(p, t);
    if (p.frozenUntil > t) return fail("frozen");
    const gun = WEAPONS[p.weapon];
    if (p.reloadUntil > t || p.mags[p.weapon] === gun.magSize) return fail("no_need");
    if (p.reserve[gun.caliber] <= 0) return fail("no_ammo");
    p.reloadUntil = t + gun.reloadMs;
    return { ok: true };
  }

  /** Switch guns. A reload in progress is dropped, as in most shooters. */
  switchWeapon(room: Room, playerId: string, weapon: unknown): Result {
    const t = this.now();
    const p = room.players.get(playerId);
    if (!p || room.phase !== "playing") return fail("not_playing");
    if (!isWeaponId(weapon)) return fail("bad_weapon");
    this.refresh(p, t);
    if (p.frozenUntil > t) return fail("frozen");
    if (p.weapon === weapon) return fail("no_need");
    p.weapon = weapon;
    p.reloadUntil = 0;
    p.switchUntil = t + this.rules.switchMs;
    return { ok: true };
  }

  hit(
    room: Room,
    shooterId: string,
    pulseId: number,
    targetId: string,
    confidence: number,
    part: BodyPart = "body",
  ): Result<{ event: HitEvent }> {
    const t = this.now();
    if (this.tick(room)) return fail("match_over");
    if (room.phase !== "playing") return fail("not_playing");
    const pulse = room.pulses.get(pulseId);
    if (!pulse || pulse.shooterId !== shooterId) return fail("unknown_pulse");
    if (pulse.used) return fail("pulse_used");
    if (t - pulse.at > this.rules.hitWindowMs) return fail("pulse_expired");
    if (!(confidence >= this.rules.minConfidence && confidence <= 1)) return fail("low_confidence");
    if (part !== "body" && part !== "head") return fail("bad_part");
    const shooter = room.players.get(shooterId);
    const target = room.players.get(targetId);
    if (!shooter || !target) return fail("not_in_room");
    if (shooter.id === target.id) return fail("self_hit");
    if (shooter.team === target.team) return fail("friendly");
    this.refresh(target, t);
    if (target.frozenUntil > t) return fail("target_frozen");

    pulse.used = true;
    shooter.hits += 1;
    if (part === "head") shooter.headshots += 1;
    const damage = damageFor(WEAPONS[pulse.weapon], part);
    target.shield = Math.max(0, target.shield - damage);
    const frozen = target.shield === 0;
    if (frozen) {
      target.frozenUntil = t + this.rules.freezeMs;
      target.frozenCount += 1;
      shooter.tags += 1;
      room.score[shooter.team] += 1;
    }
    return {
      ok: true,
      event: {
        shooterId,
        targetId,
        weapon: pulse.weapon,
        part,
        damage,
        frozen,
        targetShield: target.shield,
      },
    };
  }

  /** Ends the round when its time is up. Returns true if it just ended. */
  tick(room: Room): boolean {
    if (room.phase === "playing" && this.now() >= room.endsAt) {
      room.phase = "ended";
      return true;
    }
    return false;
  }

  /**
   * Brings shield and ammo up to date. A frozen player comes back with a full
   * shield and a fresh loadout; a finished reload moves spares into the magazine.
   */
  private refresh(p: Player, t: number): void {
    if (p.frozenUntil && p.frozenUntil <= t) {
      p.frozenUntil = 0;
      p.shield = this.rules.shieldMax;
      const fresh = freshLoadout();
      p.mags = fresh.mags;
      p.reserve = fresh.reserve;
      p.reloadUntil = 0;
    }
    if (p.reloadUntil && p.reloadUntil <= t) {
      p.reloadUntil = 0;
      const gun = WEAPONS[p.weapon];
      const moved = Math.min(gun.magSize - p.mags[p.weapon], p.reserve[gun.caliber]);
      p.mags[p.weapon] += moved;
      p.reserve[gun.caliber] -= moved;
    }
  }

  private prunePulses(room: Room, t: number): void {
    for (const [id, pulse] of room.pulses) {
      if (t - pulse.at > this.rules.hitWindowMs * 2) room.pulses.delete(id);
    }
  }

  /** Drops empty or stale rooms. */
  sweep(maxAgeMs = 6 * 60 * 60_000): void {
    const t = this.now();
    for (const [code, room] of this.rooms) {
      const anyone = [...room.players.values()].some((p) => p.connected);
      if (!anyone || t - room.createdAt > maxAgeMs) this.rooms.delete(code);
    }
  }

  // ---------- what phones see ----------

  /** Public state for every phone in the room. Never includes tokens. */
  snapshot(room: Room) {
    const t = this.now();
    const players = [...room.players.values()].map((p) => {
      if (room.phase === "playing") this.refresh(p, t);
      return {
        id: p.id,
        name: p.name,
        team: p.team,
        color: p.color,
        connected: p.connected,
        shield: p.shield,
        frozenMs: Math.max(0, p.frozenUntil - t),
        weapon: p.weapon,
        mags: p.mags,
        reserve: p.reserve,
        reloadMs: Math.max(0, p.reloadUntil - t),
        switchMs: Math.max(0, p.switchUntil - t),
        pulses: p.pulses,
        hits: p.hits,
        headshots: p.headshots,
        tags: p.tags,
        frozenCount: p.frozenCount,
        suspect:
          p.pulses >= this.rules.suspectMinPulses &&
          p.hits / p.pulses > this.rules.suspectHitRate,
      };
    });
    return {
      code: room.code,
      hostId: room.hostId,
      phase: room.phase,
      timeLeftMs: room.phase === "playing" ? Math.max(0, room.endsAt - t) : 0,
      score: room.score,
      rules: {
        shieldMax: this.rules.shieldMax,
        minConfidence: this.rules.minConfidence,
        freezeMs: this.rules.freezeMs,
        weapons: WEAPON_ORDER.map((id) => WEAPONS[id]),
      },
      players,
    };
  }

  private newPlayer(name: string, team: Team): Player {
    return {
      id: randomBytes(6).toString("hex"),
      token: randomBytes(18).toString("base64url"),
      name,
      team,
      color: null,
      connected: true,
      shield: this.rules.shieldMax,
      frozenUntil: 0,
      ...freshLoadout(),
      reloadUntil: 0,
      switchUntil: 0,
      lastFireAt: 0,
      pulses: 0,
      hits: 0,
      headshots: 0,
      tags: 0,
      frozenCount: 0,
    };
  }

  private newCode(): string {
    for (;;) {
      let code = "";
      for (let i = 0; i < 4; i++) code += CODE_LETTERS[randomInt(CODE_LETTERS.length)];
      if (!this.rooms.has(code)) return code;
    }
  }
}

export function cleanName(name: unknown): string {
  if (typeof name !== "string") return "";
  return name.replace(/[\u0000-\u001f<>]/g, "").trim().slice(0, 20);
}

export function hueDistance(a: number, b: number): number {
  const d = Math.abs(a - b) % 360;
  return d > 180 ? 360 - d : d;
}

function validHsv(c: Hsv): boolean {
  return (
    c !== null &&
    typeof c === "object" &&
    Number.isFinite(c.h) && c.h >= 0 && c.h < 360 &&
    Number.isFinite(c.s) && c.s >= 0 && c.s <= 1 &&
    Number.isFinite(c.v) && c.v >= 0 && c.v <= 1
  );
}

const round1 = (n: number) => Math.round(n * 10) / 10;
const round2 = (n: number) => Math.round(n * 100) / 100;
