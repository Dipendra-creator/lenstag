import { test } from "node:test";
import assert from "node:assert/strict";
import { Game, DEFAULT_RULES, hueDistance } from "../src/game.js";

/** A game with a clock the test moves by hand. */
function setup() {
  let now = 1_000_000;
  const game = new Game(DEFAULT_RULES, () => now);
  const clock = {
    advance(ms: number) {
      now += ms;
    },
  };
  const c = game.createRoom("Aarav");
  assert.ok(c.ok);
  const room = c.room;
  const red = c.player;
  const j = game.joinRoom(room.code, "Neha");
  assert.ok(j.ok);
  const blue = j.player;
  assert.equal(blue.team, "blue", "second player balances onto blue");
  assert.ok(game.setColor(room, red.id, { h: 0, s: 0.8, v: 0.8 }).ok);
  assert.ok(game.setColor(room, blue.id, { h: 210, s: 0.8, v: 0.8 }).ok);
  return { game, clock, room, red, blue };
}

test("room codes are 4 letters and joining is case-insensitive", () => {
  const game = new Game();
  const c = game.createRoom("Host");
  assert.ok(c.ok);
  assert.match(c.room.code, /^[A-Z]{4}$/);
  assert.ok(game.joinRoom(c.room.code.toLowerCase(), "Guest").ok);
});

test("join refuses bad rooms, taken names and full rooms", () => {
  const game = new Game({ ...DEFAULT_RULES, maxPlayers: 2 });
  const c = game.createRoom("Host");
  assert.ok(c.ok);
  assert.deepEqual(game.joinRoom("ZZZZ", "x"), { ok: false, reason: "no_such_room" });
  assert.deepEqual(game.joinRoom(c.room.code, "host"), { ok: false, reason: "name_taken" });
  assert.ok(game.joinRoom(c.room.code, "Two").ok);
  assert.deepEqual(game.joinRoom(c.room.code, "Three"), { ok: false, reason: "room_full" });
});

test("colours must be bright and different from everyone else's", () => {
  const { game, room, red } = setup();
  assert.deepEqual(game.setColor(room, red.id, { h: 215, s: 0.8, v: 0.8 }), {
    ok: false,
    reason: "color_too_close",
  });
  assert.deepEqual(game.setColor(room, red.id, { h: 90, s: 0.1, v: 0.8 }), {
    ok: false,
    reason: "color_too_dull",
  });
  assert.equal(hueDistance(350, 10), 20);
});

test("only the host can start, and only with both teams calibrated", () => {
  const game = new Game();
  const c = game.createRoom("Host");
  assert.ok(c.ok);
  assert.deepEqual(game.start(c.room, c.player.id), { ok: false, reason: "need_both_teams" });
  const j = game.joinRoom(c.room.code, "Guest");
  assert.ok(j.ok);
  assert.deepEqual(game.start(c.room, j.player.id), { ok: false, reason: "not_host" });
  assert.deepEqual(game.start(c.room, c.player.id), { ok: false, reason: "colors_missing" });
});

test("four hits freeze a player and score a tag; the freeze wears off", () => {
  const { game, clock, room, red, blue } = setup();
  assert.ok(game.start(room, red.id).ok);
  for (let i = 0; i < 4; i++) {
    clock.advance(500);
    const f = game.fire(room, red.id);
    assert.ok(f.ok);
    const h = game.hit(room, red.id, f.pulseId, blue.id, 0.9);
    assert.ok(h.ok);
    assert.equal(h.event.frozen, i === 3);
  }
  assert.equal(room.score.red, 1);
  assert.equal(game.fire(room, blue.id).ok, false, "frozen players can't fire");

  clock.advance(500);
  const f = game.fire(room, red.id);
  assert.ok(f.ok);
  assert.deepEqual(game.hit(room, red.id, f.pulseId, blue.id, 0.9), {
    ok: false,
    reason: "target_frozen",
  });

  clock.advance(DEFAULT_RULES.freezeMs);
  const back = game.snapshot(room).players.find((p) => p.id === blue.id)!;
  assert.equal(back.shield, DEFAULT_RULES.shieldMax);
  assert.equal(back.frozenMs, 0);
});

test("the server enforces fire rate, ammo and reload", () => {
  const { game, clock, room, red } = setup();
  assert.ok(game.start(room, red.id).ok);
  assert.ok(game.fire(room, red.id).ok);
  assert.deepEqual(game.fire(room, red.id), { ok: false, reason: "too_fast" });
  for (let i = 1; i < DEFAULT_RULES.magSize; i++) {
    clock.advance(DEFAULT_RULES.fireGapMs);
    assert.ok(game.fire(room, red.id).ok);
  }
  clock.advance(DEFAULT_RULES.fireGapMs);
  assert.deepEqual(game.fire(room, red.id), { ok: false, reason: "reloading" });
  clock.advance(DEFAULT_RULES.reloadMs);
  assert.ok(game.fire(room, red.id).ok);
});

test("hit claims are checked: own pulse, once, in time, confident, not friendly", () => {
  const { game, clock, room, red, blue } = setup();
  const k = game.joinRoom(room.code, "Kabir");
  assert.ok(k.ok);
  assert.equal(k.player.team, "red");
  assert.ok(game.setColor(room, k.player.id, { h: 120, s: 0.8, v: 0.8 }).ok);
  assert.ok(game.start(room, red.id).ok);

  const f = game.fire(room, red.id);
  assert.ok(f.ok);
  assert.deepEqual(game.hit(room, blue.id, f.pulseId, red.id, 0.9), { ok: false, reason: "unknown_pulse" });
  assert.deepEqual(game.hit(room, red.id, f.pulseId, red.id, 0.9), { ok: false, reason: "self_hit" });
  assert.deepEqual(game.hit(room, red.id, f.pulseId, k.player.id, 0.9), { ok: false, reason: "friendly" });
  assert.deepEqual(game.hit(room, red.id, f.pulseId, blue.id, 0.3), { ok: false, reason: "low_confidence" });
  assert.ok(game.hit(room, red.id, f.pulseId, blue.id, 0.9).ok);
  assert.deepEqual(game.hit(room, red.id, f.pulseId, blue.id, 0.9), { ok: false, reason: "pulse_used" });

  clock.advance(500);
  const late = game.fire(room, red.id);
  assert.ok(late.ok);
  clock.advance(DEFAULT_RULES.hitWindowMs + 1);
  assert.deepEqual(game.hit(room, red.id, late.pulseId, blue.id, 0.9), { ok: false, reason: "pulse_expired" });
});

test("the round ends on time and refuses pulses afterwards", () => {
  const { game, clock, room, red } = setup();
  assert.ok(game.start(room, red.id, 10_000).ok);
  clock.advance(10_000);
  assert.deepEqual(game.fire(room, red.id), { ok: false, reason: "match_over" });
  assert.equal(room.phase, "ended");
  assert.ok(game.start(room, red.id).ok, "host can start a rematch");
});

test("snapshots never leak tokens", () => {
  const { game, room } = setup();
  assert.ok(!JSON.stringify(game.snapshot(room)).includes("token"));
});

test("a player hitting almost every pulse is flagged", () => {
  const { game, clock, room, red, blue } = setup();
  assert.ok(game.start(room, red.id).ok);
  let shots = 0;
  while (shots < 20) {
    clock.advance(DEFAULT_RULES.reloadMs + DEFAULT_RULES.freezeMs);
    const f = game.fire(room, red.id);
    if (!f.ok) continue;
    shots++;
    game.hit(room, red.id, f.pulseId, blue.id, 0.95);
  }
  const me = game.snapshot(room).players.find((p) => p.id === red.id)!;
  assert.equal(me.suspect, true);
});
