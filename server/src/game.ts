// LensTag game rules. Pure logic with an injectable clock, so it can be tested
// without sockets or timers. The server is the referee: phones only ask.

import { randomBytes, randomInt } from "node:crypto";

export type Team = "red" | "blue";
export type Phase = "lobby" | "playing" | "ended";

export interface Rules {
  maxPlayers: number;
  shieldMax: number;
  damage: number;
  freezeMs: number;
  magSize: number;
  reloadMs: number;
  fireGapMs: number;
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
  damage: 25,
  freezeMs: 10_000,
  magSize: 10,
  reloadMs: 2_000,
  fireGapMs: 400,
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
  ammo: number;
  reloadUntil: number;
  lastFireAt: number;
  pulses: number;
  hits: number;
  tags: number;
  frozenCount: number;
}

interface Pulse {
  id: number;
  shooterId: string;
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

export interface HitEvent {
  shooterId: string;
  targetId: string;
  frozen: boolean;
  targetShield: number;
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
        ammo: this.rules.magSize,
        reloadUntil: 0,
        lastFireAt: 0,
        pulses: 0,
        hits: 0,
        tags: 0,
        frozenCount: 0,
      });
    }
    return { ok: true };
  }

  // ---------- the round ----------

  fire(room: Room, playerId: string): Result<{ pulseId: number }> {
    const t = this.now();
    if (this.tick(room)) return fail("match_over");
    if (room.phase !== "playing") return fail("not_playing");
    const p = room.players.get(playerId);
    if (!p) return fail("not_in_room");
    this.refresh(p, t);
    if (p.frozenUntil > t) return fail("frozen");
    if (p.reloadUntil > t) return fail("reloading");
    if (p.ammo <= 0) return fail("empty");
    if (p.lastFireAt && t - p.lastFireAt < this.rules.fireGapMs) return fail("too_fast");
    p.ammo -= 1;
    p.lastFireAt = t;
    p.pulses += 1;
    if (p.ammo === 0) p.reloadUntil = t + this.rules.reloadMs;
    const id = room.nextPulseId++;
    room.pulses.set(id, { id, shooterId: playerId, at: t, used: false });
    this.prunePulses(room, t);
    return { ok: true, pulseId: id };
  }

  reload(room: Room, playerId: string): Result {
    const t = this.now();
    const p = room.players.get(playerId);
    if (!p || room.phase !== "playing") return fail("not_playing");
    this.refresh(p, t);
    if (p.reloadUntil > t || p.ammo === this.rules.magSize) return fail("no_need");
    p.reloadUntil = t + this.rules.reloadMs;
    return { ok: true };
  }

  hit(
    room: Room,
    shooterId: string,
    pulseId: number,
    targetId: string,
    confidence: number,
  ): Result<{ event: HitEvent }> {
    const t = this.now();
    if (this.tick(room)) return fail("match_over");
    if (room.phase !== "playing") return fail("not_playing");
    const pulse = room.pulses.get(pulseId);
    if (!pulse || pulse.shooterId !== shooterId) return fail("unknown_pulse");
    if (pulse.used) return fail("pulse_used");
    if (t - pulse.at > this.rules.hitWindowMs) return fail("pulse_expired");
    if (!(confidence >= this.rules.minConfidence && confidence <= 1)) return fail("low_confidence");
    const shooter = room.players.get(shooterId);
    const target = room.players.get(targetId);
    if (!shooter || !target) return fail("not_in_room");
    if (shooter.id === target.id) return fail("self_hit");
    if (shooter.team === target.team) return fail("friendly");
    this.refresh(target, t);
    if (target.frozenUntil > t) return fail("target_frozen");

    pulse.used = true;
    shooter.hits += 1;
    target.shield = Math.max(0, target.shield - this.rules.damage);
    const frozen = target.shield === 0;
    if (frozen) {
      target.frozenUntil = t + this.rules.freezeMs;
      target.frozenCount += 1;
      shooter.tags += 1;
      room.score[shooter.team] += 1;
    }
    return {
      ok: true,
      event: { shooterId, targetId, frozen, targetShield: target.shield },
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

  /** Brings shield and ammo up to date after a freeze or a reload. */
  private refresh(p: Player, t: number): void {
    if (p.frozenUntil && p.frozenUntil <= t) {
      p.frozenUntil = 0;
      p.shield = this.rules.shieldMax;
    }
    if (p.reloadUntil && p.reloadUntil <= t) {
      p.reloadUntil = 0;
      p.ammo = this.rules.magSize;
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
        ammo: p.ammo,
        reloadMs: Math.max(0, p.reloadUntil - t),
        pulses: p.pulses,
        hits: p.hits,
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
        magSize: this.rules.magSize,
        minConfidence: this.rules.minConfidence,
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
      ammo: this.rules.magSize,
      reloadUntil: 0,
      lastFireAt: 0,
      pulses: 0,
      hits: 0,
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
