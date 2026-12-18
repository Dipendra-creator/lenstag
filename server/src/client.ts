// A tiny scripted client, used by the bot match and the socket tests.

import { WebSocket } from "ws";

export class TestClient {
  readonly ws: WebSocket;
  readonly inbox: any[] = [];
  private waiters: { match: (m: any) => boolean; resolve: (m: any) => void }[] = [];
  playerId = "";
  token = "";
  code = "";
  state: any = null;

  private constructor(url: string) {
    this.ws = new WebSocket(url);
    this.ws.on("message", (data) => {
      const msg = JSON.parse(data.toString());
      if (msg.t === "welcome") {
        this.playerId = msg.playerId;
        this.token = msg.token;
        this.code = msg.code;
      }
      if (msg.t === "state") this.state = msg.room;
      this.inbox.push(msg);
      for (const w of [...this.waiters]) {
        if (w.match(msg)) {
          this.waiters.splice(this.waiters.indexOf(w), 1);
          w.resolve(msg);
        }
      }
    });
  }

  static async connect(url: string): Promise<TestClient> {
    const c = new TestClient(url);
    await new Promise<void>((ok, bad) => {
      c.ws.once("open", () => ok());
      c.ws.once("error", bad);
    });
    return c;
  }

  send(msg: object): void {
    this.ws.send(JSON.stringify(msg));
  }

  /** Waits for the next message (from now on) that matches. */
  next(match: (m: any) => boolean, timeoutMs = 3_000): Promise<any> {
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error("timed out waiting for message")), timeoutMs);
      this.waiters.push({
        match,
        resolve: (m) => {
          clearTimeout(timer);
          resolve(m);
        },
      });
    });
  }

  /** Sends a message and waits for the first reply of one of the given types. */
  async ask(msg: object, ...types: string[]): Promise<any> {
    const p = this.next((m) => types.includes(m.t));
    this.send(msg);
    return p;
  }

  close(): void {
    this.ws.close();
  }
}
