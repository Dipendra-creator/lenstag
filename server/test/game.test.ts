import { test } from "node:test";
import assert from "node:assert/strict";
import { Game, DEFAULT_RULES, hueDistance } from "../src/game.js";
import { WEAPONS, START_RESERVE, damageFor } from "../src/weapons.js";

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

test("Falcon body hits: five freeze a player and score a tag; the freeze wears off", () => {
  const { game, clock, room, red, blue } = setup();
  assert.ok(game.start(room, red.id).ok);
  // Everyone starts with the Falcon AR: 22 a body hit, so the 5th hit empties 100.
  for (let i = 0; i < 5; i++) {
    clock.advance(200);
    const f = game.fire(room, red.id);
    assert.ok(f.ok);
    assert.equal(f.weapon, "falcon");
    const h = game.hit(room, red.id, f.pulseId, blue.id, 0.9);
    assert.ok(h.ok);
    assert.equal(h.event.damage, 22);
    assert.equal(h.event.frozen, i === 4);
  }
  assert.equal(room.score.red, 1);
  assert.equal(game.fire(room, blue.id).ok, false, "frozen players can't fire");

  clock.advance(200);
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

test("headshots do more damage, and each gun hits differently", () => {
  assert.equal(damageFor(WEAPONS.viper, "body"), 18);
  assert.equal(damageFor(WEAPONS.viper, "head"), 36);
  assert.equal(damageFor(WEAPONS.hornet, "body"), 12);
  assert.equal(damageFor(WEAPONS.falcon, "head"), 39);
  assert.equal(damageFor(WEAPONS.longbow, "head"), 130, "a sniper headshot freezes in one");

  const { game, clock, room, red, blue } = setup();
  assert.ok(game.start(room, red.id).ok);
  assert.ok(game.switchWeapon(room, red.id, "longbow").ok);
  clock.advance(DEFAULT_RULES.switchMs);
  const f = game.fire(room, red.id);
  assert.ok(f.ok);
  assert.equal(f.weapon, "longbow");
  const h = game.hit(room, red.id, f.pulseId, blue.id, 0.9, "head");
  assert.ok(h.ok);
  assert.equal(h.event.part, "head");
  assert.equal(h.event.frozen, true);
  const me = game.snapshot(room).players.find((p) => p.id === red.id)!;
  assert.equal(me.headshots, 1);
});

test("the damage follows the gun that fired, even after a switch", () => {
  const { game, clock, room, red, blue } = setup();
  assert.ok(game.start(room, red.id).ok);
  assert.ok(game.switchWeapon(room, red.id, "viper").ok);
  clock.advance(DEFAULT_RULES.switchMs);
  const f = game.fire(room, red.id);
  assert.ok(f.ok);
  assert.ok(game.switchWeapon(room, red.id, "longbow").ok);
  const h = game.hit(room, red.id, f.pulseId, blue.id, 0.9);
  assert.ok(h.ok);
  assert.equal(h.event.damage, 18);
});

test("switching guns takes a moment and drops a reload", () => {
  const { game, clock, room, red } = setup();
  assert.ok(game.start(room, red.id).ok);
  assert.deepEqual(game.switchWeapon(room, red.id, "bazooka"), { ok: false, reason: "bad_weapon" });
  assert.deepEqual(game.switchWeapon(room, red.id, "falcon"), { ok: false, reason: "no_need" });
  assert.ok(game.fire(room, red.id).ok);
  assert.ok(game.reload(room, red.id).ok);
  assert.ok(game.switchWeapon(room, red.id, "hornet").ok);
  assert.deepEqual(game.fire(room, red.id), { ok: false, reason: "switching" });
  clock.advance(DEFAULT_RULES.switchMs);
  assert.ok(game.fire(room, red.id).ok);
  const me = game.snapshot(room).players.find((p) => p.id === red.id)!;
  assert.equal(me.reloadMs, 0, "the Falcon reload was dropped");
  assert.equal(me.mags.falcon, 29);
  assert.equal(me.mags.hornet, 29);
});

test("the server enforces fire rate, magazines, reloads and spare ammo", () => {
  const { game, clock, room, red } = setup();
  const gun = WEAPONS.falcon;
  assert.ok(game.start(room, red.id).ok);
  assert.ok(game.fire(room, red.id).ok);
  assert.deepEqual(game.fire(room, red.id), { ok: false, reason: "too_fast" });
  for (let i = 1; i < gun.magSize; i++) {
    clock.advance(gun.fireGapMs);
    assert.ok(game.fire(room, red.id).ok);
  }
  // The magazine is empty, so a reload started on its own.
  clock.advance(gun.fireGapMs);
  assert.deepEqual(game.fire(room, red.id), { ok: false, reason: "reloading" });
  clock.advance(gun.reloadMs);
  let me = game.snapshot(room).players.find((p) => p.id === red.id)!;
  assert.equal(me.mags.falcon, gun.magSize);
  assert.equal(me.reserve["5.56mm"], START_RESERVE["5.56mm"] - gun.magSize);

  // Fire everything that's left: the spares run out and the gun stays empty.
  let fired = gun.magSize;
  for (let i = 0; i < 100; i++) {
    clock.advance(gun.reloadMs); // 100 tries fit inside the 5-minute round
    if (game.fire(room, red.id).ok) fired++;
  }
  assert.equal(fired, gun.magSize + START_RESERVE["5.56mm"]);
  assert.deepEqual(game.fire(room, red.id), { ok: false, reason: "empty" });
  assert.deepEqual(game.reload(room, red.id), { ok: false, reason: "no_ammo" });
  me = game.snapshot(room).players.find((p) => p.id === red.id)!;
  assert.equal(me.reserve["5.56mm"], 0);
  assert.equal(me.reloadMs, 0);
});

test("Wi-Fi bunching: shots a little early are still allowed", () => {
  const { game, clock, room, red } = setup();
  assert.ok(game.start(room, red.id).ok);
  assert.ok(game.fire(room, red.id).ok);
  clock.advance(Math.ceil(WEAPONS.falcon.fireGapMs * DEFAULT_RULES.fireGapSlack));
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
  assert.deepEqual(game.hit(room, red.id, f.pulseId, blue.id, 0.9, "leg" as any), { ok: false, reason: "bad_part" });
  assert.ok(game.hit(room, red.id, f.pulseId, blue.id, 0.9).ok);
  assert.deepEqual(game.hit(room, red.id, f.pulseId, blue.id, 0.9), { ok: false, reason: "pulse_used" });

  clock.advance(200);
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
    clock.advance(WEAPONS.falcon.reloadMs + DEFAULT_RULES.freezeMs);
    const f = game.fire(room, red.id);
    if (!f.ok) continue;
    shots++;
    game.hit(room, red.id, f.pulseId, blue.id, 0.95);
  }
  const me = game.snapshot(room).players.find((p) => p.id === red.id)!;
  assert.equal(me.suspect, true);
});
