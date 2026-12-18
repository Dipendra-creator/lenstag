// Runs a short match with four bot players against a local server, so you can
// watch a whole round without phones:  npm run bots

import { startServer } from "./server.js";
import { WEAPONS, type WeaponId } from "./weapons.js";
import { TestClient } from "./client.js";

const ROUND_MS = 15_000;
const server = await startServer({ port: 0, roundMs: ROUND_MS });
const url = `ws://localhost:${server.port}`;
console.log(`Bot match on ${url}, round length ${ROUND_MS / 1000}s\n`);

const names = ["Aarav", "Neha", "Kabir", "Isha"];
const colors = [
  { h: 0, s: 0.8, v: 0.8 }, // red shirt
  { h: 120, s: 0.7, v: 0.7 }, // green
  { h: 50, s: 0.8, v: 0.9 }, // yellow
  { h: 220, s: 0.8, v: 0.7 }, // blue
];

const bots: TestClient[] = [];
const host = await TestClient.connect(url);
await host.ask({ t: "create", name: names[0] }, "welcome");
bots.push(host);
for (const name of names.slice(1)) {
  const b = await TestClient.connect(url);
  await b.ask({ t: "join", code: host.code, name }, "welcome");
  bots.push(b);
}
console.log(`Room ${host.code}: ${names.join(", ")} joined`);

for (const [i, b] of bots.entries()) {
  await b.ask({ t: "color", ...colors[i] }, "state", "denied");
}
// Teams were balanced on join: 1st and 3rd red, 2nd and 4th blue.
const playing = bots.map((b) => b.next((m) => m.t === "state" && m.room.phase === "playing"));
host.send({ t: "start" });
await Promise.all(playing);
console.log("Round started\n");

const nameOf = (id: string) => host.state.players.find((p: any) => p.id === id)?.name ?? id;
host.ws.on("message", (raw) => {
  const m = JSON.parse(raw.toString());
  if (m.t === "tagged") {
    console.log(
      `  ${nameOf(m.shooterId)} hit ${nameOf(m.targetId)} with the ${WEAPONS[m.weapon as WeaponId]?.name ?? m.weapon}` +
        (m.part === "head" ? " (HEADSHOT)" : "") +
        ` for ${m.damage}` +
        (m.frozen ? "  -> FROZEN" : `  (shield ${m.targetShield})`),
    );
  }
});

const loops = bots.map((b) =>
  (async () => {
    while (b.state?.phase === "playing") {
      await new Promise((r) => setTimeout(r, 300 + Math.random() * 500));
      if (Math.random() < 0.08) {
        const guns = ["viper", "hornet", "falcon", "longbow"];
        b.send({ t: "weapon", weapon: guns[Math.floor(Math.random() * guns.length)] });
        continue;
      }
      const reply = await b.ask({ t: "fire" }, "fired", "denied").catch(() => null);
      if (reply?.t !== "fired" || Math.random() < 0.45) continue; // a miss
      const me = b.state.players.find((p: any) => p.id === b.playerId);
      const foes = b.state.players.filter((p: any) => p.team !== me.team && p.frozenMs === 0);
      if (!foes.length) continue;
      const target = foes[Math.floor(Math.random() * foes.length)];
      const part = Math.random() < 0.2 ? "head" : "body";
      b.send({ t: "hit", pulseId: reply.pulseId, targetId: target.id, confidence: 0.85, part });
    }
  })(),
);

await host.next((m) => m.t === "ended", ROUND_MS + 5_000);
await Promise.all(loops);
await new Promise((r) => setTimeout(r, 200)); // let the final state arrive
const s = host.state;
console.log(`\nRound over. Red ${s.score.red} : Blue ${s.score.blue}`);
for (const p of s.players) {
  const acc = p.pulses ? Math.round((100 * p.hits) / p.pulses) : 0;
  console.log(`  ${p.name.padEnd(6)} ${p.team.padEnd(4)} tags ${p.tags}  hits ${p.hits}/${p.pulses} (${acc}%)  headshots ${p.headshots}`);
}
bots.forEach((b) => b.close());
await server.close();
