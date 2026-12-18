// WebSocket transport for LensTag. Each phone keeps one socket open.
// Messages are JSON objects with a `t` field; see PROTOCOL.md.

import { createServer, type Server as HttpServer } from "node:http";
import { WebSocketServer, WebSocket } from "ws";
import { Game, type Room, type Team, type Rules, DEFAULT_RULES } from "./game.js";

export interface ServerOptions {
  port: number;
  host?: string;
  rules?: Rules;
  /** Round length override, handy for quick tests. */
  roundMs?: number;
  log?: (msg: string) => void;
}

interface Conn {
  ws: WebSocket;
  room?: Room;
  playerId?: string;
  /** Simple flood guard: messages allowed in the current second. */
  budget: number;
  budgetAt: number;
}

const MAX_MSGS_PER_SEC = 30;
const MAX_MSG_BYTES = 2_048;

export interface RunningServer {
  port: number;
  game: Game;
  close(): Promise<void>;
}

export function startServer(opts: ServerOptions): Promise<RunningServer> {
  const log = opts.log ?? (() => {});
  const game = new Game(opts.rules ?? DEFAULT_RULES);
  const conns = new Set<Conn>();

  const http: HttpServer = createServer((req, res) => {
    if (req.url === "/health") {
      res.writeHead(200, { "content-type": "application/json" });
      res.end(JSON.stringify({ ok: true, rooms: game.rooms.size }));
      return;
    }
    res.writeHead(404).end();
  });
  const wss = new WebSocketServer({ server: http, maxPayload: MAX_MSG_BYTES });

  const send = (ws: WebSocket, msg: object) => {
    if (ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify(msg));
  };
  const broadcast = (room: Room, msg: object) => {
    for (const c of conns) if (c.room === room) send(c.ws, msg);
  };
  const pushState = (room: Room) => broadcast(room, { t: "state", room: game.snapshot(room) });

  // Push state every second during a round so clocks, freezes and reloads tick down
  // on every phone, and end rounds on time.
  // A round can end inside any action (a late pulse) or on this timer; either
  // way every phone hears "ended" exactly once per round.
  const announced = new WeakMap<Room, number>();
  const checkEnd = (room: Room) => {
    game.tick(room);
    if (room.phase === "ended" && announced.get(room) !== room.startedAt) {
      announced.set(room, room.startedAt);
      broadcast(room, { t: "ended", score: room.score });
      pushState(room);
      log(`room ${room.code} ended red ${room.score.red} blue ${room.score.blue}`);
    }
  };
  const ticker = setInterval(() => {
    const live = new Set<Room>();
    for (const c of conns) if (c.room) live.add(c.room);
    for (const room of live) {
      checkEnd(room);
      if (room.phase === "playing") pushState(room);
    }
  }, 1_000);
  const sweeper = setInterval(() => game.sweep(), 10 * 60_000);

  wss.on("connection", (ws) => {
    const conn: Conn = { ws, budget: MAX_MSGS_PER_SEC, budgetAt: Date.now() };
    conns.add(conn);

    ws.on("message", (data) => {
      const t = Date.now();
      if (t - conn.budgetAt >= 1_000) {
        conn.budget = MAX_MSGS_PER_SEC;
        conn.budgetAt = t;
      }
      if (--conn.budget < 0) return; // drop floods silently

      let msg: any;
      try {
        msg = JSON.parse(data.toString());
      } catch {
        return send(ws, { t: "error", reason: "bad_json" });
      }
      if (!msg || typeof msg !== "object" || typeof msg.t !== "string") {
        return send(ws, { t: "error", reason: "bad_message" });
      }
      handle(conn, msg);
    });

    ws.on("close", () => {
      conns.delete(conn);
      if (conn.room && conn.playerId) {
        game.leave(conn.room, conn.playerId);
        if (game.rooms.has(conn.room.code)) pushState(conn.room);
      }
    });
  });

  function handle(conn: Conn, msg: any) {
    const { ws } = conn;
    const deny = (reason: string) => send(ws, { t: "denied", action: msg.t, reason });
    const join = (room: Room, player: { id: string; token: string }) => {
      conn.room = room;
      conn.playerId = player.id;
      send(ws, { t: "welcome", code: room.code, playerId: player.id, token: player.token });
      pushState(room);
    };

    // Messages allowed before joining a room.
    if (msg.t === "create" || msg.t === "join" || msg.t === "resume") {
      if (conn.room) return deny("already_in_room");
      const r =
        msg.t === "create"
          ? game.createRoom(msg.name)
          : msg.t === "join"
            ? game.joinRoom(String(msg.code ?? ""), msg.name)
            : game.resume(String(msg.code ?? ""), String(msg.playerId ?? ""), String(msg.token ?? ""));
      if (!r.ok) return deny(r.reason);
      log(`${msg.t} ${r.room.code} by ${r.player.name}`);
      return join(r.room, r.player);
    }

    const room = conn.room;
    const me = conn.playerId;
    if (!room || !me) return deny("not_in_room");
    try {
      route(conn, msg, room, me, deny);
    } finally {
      checkEnd(room);
    }
  }

  function route(conn: Conn, msg: any, room: Room, me: string, deny: (reason: string) => void) {
    const { ws } = conn;

    switch (msg.t) {
      case "team": {
        if (msg.team !== "red" && msg.team !== "blue") return deny("bad_team");
        const r = game.setTeam(room, me, msg.team as Team);
        return r.ok ? pushState(room) : deny(r.reason);
      }
      case "color": {
        const r = game.setColor(room, me, {
          h: Number(msg.h),
          s: Number(msg.s),
          v: Number(msg.v),
        });
        return r.ok ? pushState(room) : deny(r.reason);
      }
      case "start": {
        const r = game.start(room, me, opts.roundMs);
        if (!r.ok) return deny(r.reason);
        log(`room ${room.code} started with ${room.players.size} players`);
        broadcast(room, { t: "started" });
        return pushState(room);
      }
      case "fire": {
        // The phone may number its shots so it can match each answer to its shot.
        const seq = Number.isSafeInteger(msg.seq) ? msg.seq : null;
        const r = game.fire(room, me);
        if (!r.ok) return send(ws, { t: "denied", action: "fire", reason: r.reason, seq });
        send(ws, { t: "fired", pulseId: r.pulseId, weapon: r.weapon, seq });
        return pushState(room);
      }
      case "weapon": {
        const r = game.switchWeapon(room, me, msg.weapon);
        return r.ok ? pushState(room) : deny(r.reason);
      }
      case "reload": {
        const r = game.reload(room, me);
        return r.ok ? pushState(room) : deny(r.reason);
      }
      case "hit": {
        const r = game.hit(
          room,
          me,
          Number(msg.pulseId),
          String(msg.targetId ?? ""),
          Number(msg.confidence),
          msg.part === "head" ? "head" : "body",
        );
        if (!r.ok) return deny(r.reason);
        broadcast(room, { t: "tagged", ...r.event });
        return pushState(room);
      }
      case "leave": {
        game.leave(room, me);
        conn.room = undefined;
        conn.playerId = undefined;
        if (game.rooms.has(room.code)) pushState(room);
        return send(ws, { t: "left" });
      }
      case "ping":
        return send(ws, { t: "pong", at: msg.at ?? null, serverTime: Date.now() });
      default:
        return deny("unknown_type");
    }
  }

  return new Promise((resolve, reject) => {
    http.once("error", reject);
    http.listen(opts.port, opts.host ?? "0.0.0.0", () => {
      const addr = http.address();
      const port = typeof addr === "object" && addr ? addr.port : opts.port;
      resolve({
        port,
        game,
        close: () =>
          new Promise<void>((done) => {
            clearInterval(ticker);
            clearInterval(sweeper);
            for (const c of conns) c.ws.terminate();
            wss.close();
            http.close(() => done());
          }),
      });
    });
  });
}
