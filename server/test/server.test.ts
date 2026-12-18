import { test } from "node:test";
import assert from "node:assert/strict";
import { startServer } from "../src/server.js";
import { TestClient } from "../src/client.js";

test("two phones play a tag over WebSockets", async () => {
  const server = await startServer({ port: 0 });
  const url = `ws://localhost:${server.port}`;
  const a = await TestClient.connect(url);
  const b = await TestClient.connect(url);
  try {
    const welcome = await a.ask({ t: "create", name: "Aarav" }, "welcome");
    assert.match(welcome.code, /^[A-Z]{4}$/);
    assert.ok(welcome.token.length > 10);

    assert.equal((await b.ask({ t: "join", code: "ZZZZ", name: "Neha" }, "denied")).reason, "no_such_room");
    await b.ask({ t: "join", code: a.code, name: "Neha" }, "welcome");

    await a.ask({ t: "color", h: 0, s: 0.8, v: 0.8 }, "state");
    await b.ask({ t: "color", h: 200, s: 0.8, v: 0.8 }, "state");
    assert.equal((await b.ask({ t: "start" }, "denied")).reason, "not_host");

    const started = b.next((m) => m.t === "started");
    await a.ask({ t: "start" }, "started");
    await started;

    const fired = await a.ask({ t: "fire", seq: 7 }, "fired");
    assert.equal(fired.weapon, "falcon");
    assert.equal(fired.seq, 7);
    const tagged = b.next((m) => m.t === "tagged");
    a.send({ t: "hit", pulseId: fired.pulseId, targetId: b.playerId, confidence: 0.9, part: "head" });
    const event = await tagged;
    assert.equal(event.targetId, b.playerId);
    assert.equal(event.part, "head");
    assert.equal(event.damage, 39);
    assert.equal(event.targetShield, 61);

    const switched = await a.ask({ t: "weapon", weapon: "longbow" }, "state");
    const meNow = switched.room.players.find((p: any) => p.id === a.playerId);
    assert.equal(meNow.weapon, "longbow");
    assert.equal(switched.room.rules.weapons.length, 4);

    const again = await a.ask(
      { t: "hit", pulseId: fired.pulseId, targetId: b.playerId, confidence: 0.9 },
      "denied",
    );
    assert.equal(again.reason, "pulse_used");
  } finally {
    a.close();
    b.close();
    await server.close();
  }
});

test("a dropped phone can rejoin with its token", async () => {
  const server = await startServer({ port: 0 });
  const url = `ws://localhost:${server.port}`;
  const a = await TestClient.connect(url);
  const b = await TestClient.connect(url);
  try {
    await a.ask({ t: "create", name: "Aarav" }, "welcome");
    await b.ask({ t: "join", code: a.code, name: "Neha" }, "welcome");
    await a.ask({ t: "color", h: 0, s: 0.8, v: 0.8 }, "state");
    await b.ask({ t: "color", h: 200, s: 0.8, v: 0.8 }, "state");
    await a.ask({ t: "start" }, "started");

    const { playerId, token, code } = b;
    b.close();
    const c = await TestClient.connect(url);
    const bad = await c.ask({ t: "resume", code, playerId, token: "wrong" }, "denied");
    assert.equal(bad.reason, "bad_token");
    const ok = await c.ask({ t: "resume", code, playerId, token }, "welcome");
    assert.equal(ok.playerId, playerId);
    c.close();
  } finally {
    a.close();
    await server.close();
  }
});

test("garbage and unknown messages are refused politely", async () => {
  const server = await startServer({ port: 0 });
  const a = await TestClient.connect(`ws://localhost:${server.port}`);
  try {
    const p = a.next((m) => m.t === "error");
    a.ws.send("not json");
    assert.equal((await p).reason, "bad_json");
    assert.equal((await a.ask({ t: "fire" }, "denied")).reason, "not_in_room");
  } finally {
    a.close();
    await server.close();
  }
});

test("every phone hears when the round ends", async () => {
  const server = await startServer({ port: 0, roundMs: 300 });
  const url = `ws://localhost:${server.port}`;
  const a = await TestClient.connect(url);
  const b = await TestClient.connect(url);
  try {
    await a.ask({ t: "create", name: "Aarav" }, "welcome");
    await b.ask({ t: "join", code: a.code, name: "Neha" }, "welcome");
    await a.ask({ t: "color", h: 0, s: 0.8, v: 0.8 }, "state");
    await b.ask({ t: "color", h: 200, s: 0.8, v: 0.8 }, "state");
    const endA = a.next((m) => m.t === "ended", 3_000);
    const endB = b.next((m) => m.t === "ended", 3_000);
    a.send({ t: "start" });
    await new Promise((r) => setTimeout(r, 400));
    a.send({ t: "fire" }); // a late pulse ends the round straight away
    await Promise.all([endA, endB]);
  } finally {
    a.close();
    b.close();
    await server.close();
  }
});
