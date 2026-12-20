// Starts the LensTag server and prints the addresses phones can use.
//   PORT      port to listen on (default 8080)
//   HOST      address to listen on (default 0.0.0.0; use 127.0.0.1 behind nginx)
//   ROUND_MS  round length in milliseconds (default 5 minutes)

import { networkInterfaces } from "node:os";
import { startServer } from "./server.js";

const port = Number(process.env.PORT ?? 8080);
const host = process.env.HOST || "0.0.0.0";
const roundMs = process.env.ROUND_MS ? Number(process.env.ROUND_MS) : undefined;

const server = await startServer({
  port,
  host,
  roundMs,
  log: (m) => console.log(new Date().toISOString().slice(11, 19), m),
});

console.log(`LensTag server running on ${host}, port ${server.port}.`);
console.log("In the app, enter one of these server addresses:");
for (const list of Object.values(networkInterfaces())) {
  for (const a of list ?? []) {
    if (a.family === "IPv4" && !a.internal) console.log(`  ws://${a.address}:${server.port}`);
  }
}
console.log(`  ws://localhost:${server.port}  (Android emulator: ws://10.0.2.2:${server.port})`);

const stop = async () => {
  await server.close();
  process.exit(0);
};
process.on("SIGINT", stop);
process.on("SIGTERM", stop);
