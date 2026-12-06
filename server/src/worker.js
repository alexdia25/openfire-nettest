// The room server as a Cloudflare Worker (netplay stage N6, alexdia25/openfire#154, wiki document 201). The rules are rooms.js's, the same
// as the plain Node server's (node_server.mjs).
//
// Each room is one Durable Object, named by its code: every machine in a room reaches the same object, wherever it connects from. The
// object keeps no state of its own: the room is its open WebSockets, each tagged with its peer number (an "attachment"). So the object can
// hibernate between messages, which keeps it inside Cloudflare's free plan, and lose nothing when it does.
//   npx wrangler dev       runs it on this machine (http://127.0.0.1:8787)
//   npx wrangler deploy    puts it on the Cloudflare account wrangler is logged in to
import { DurableObject } from "cloudflare:workers";
import { CLOSE_DELAY_MS, arrive, freePeer, handle, leave, newCode, parsePath } from "./rooms.js";

const CREATE_TRIES = 8;   // a new code that is already a room is drawn again

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const want = parsePath(url.pathname);
    if (!want) {
      return url.pathname === "/" ? new Response("openfire room server\n") : new Response("not found\n", { status: 404 });
    }
    if (request.headers.get("Upgrade") !== "websocket") return new Response("expected a WebSocket\n", { status: 426 });
    if (want.kind === "join") return roomOf(env, want.code).fetch(asking(request, "join", want.code));
    for (let i = 0; i < CREATE_TRIES; i++) {
      const code = newCode();
      const res = await roomOf(env, code).fetch(asking(request, "create", code));
      if (res.status !== 409) return res;
    }
    return new Response("no free room code\n", { status: 503 });
  },
};

function roomOf(env, code) {
  return env.ROOMS.get(env.ROOMS.idFromName(code));
}

function asking(request, kind, code) {
  const headers = new Headers(request.headers);
  headers.set("X-Room-Kind", kind);
  headers.set("X-Room-Code", code);
  return new Request(request.url, { method: "GET", headers });
}

export class Room extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    // a ping is answered without waking the object
    ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair('{"t":"ping"}', '{"t":"pong"}'));
  }

  async fetch(request) {
    const kind = request.headers.get("X-Room-Kind");
    const code = request.headers.get("X-Room-Code");
    const taken = this.sockets().map((ws) => ws.deserializeAttachment().peer);
    if (kind === "create" && taken.length > 0) return new Response(null, { status: 409 });
    let peer = 0;
    let refusal = "";
    if (kind !== "create") {
      peer = freePeer(taken);
      refusal = !taken.includes(0) ? "no_room" : peer < 0 ? "full" : "";
    }
    const [client, server] = Object.values(new WebSocketPair());
    if (refusal) {
      server.accept();
      server.send(JSON.stringify({ t: "error", why: refusal }));
      setTimeout(() => server.close(1000, refusal), CLOSE_DELAY_MS);
      return new Response(null, { status: 101, webSocket: client });
    }
    this.ctx.acceptWebSocket(server);
    server.serializeAttachment({ peer, code });
    arrive(this.room(), code, peer);
    return new Response(null, { status: 101, webSocket: client });
  }

  async webSocketMessage(ws, message) {
    handle(this.room(), ws.deserializeAttachment().peer, typeof message === "string" ? message : null);
  }

  async webSocketClose(ws) {
    this.gone(ws);
  }

  async webSocketError(ws) {
    this.gone(ws);
  }

  gone(ws) {
    const a = ws.deserializeAttachment();
    if (!a || a.gone) return;
    ws.serializeAttachment({ ...a, gone: true });
    try {
      ws.close(1000, "bye");
    } catch {
      // already closed
    }
    leave(this.room(ws), a.peer);
  }

  /** This room's open connections (`without` one that is going). */
  sockets(without = null) {
    return this.ctx.getWebSockets().filter((ws) => ws !== without && !ws.deserializeAttachment()?.gone);
  }

  /** The room as rooms.js wants it: peer -> send, and close(peer). */
  room(without = null) {
    const byPeer = new Map();
    for (const ws of this.sockets(without)) byPeer.set(ws.deserializeAttachment().peer, ws);
    const peers = new Map();
    for (const [p, ws] of byPeer) {
      peers.set(p, (m) => {
        try {
          ws.send(JSON.stringify(m));
        } catch {
          // closing
        }
      });
    }
    return {
      peers,
      close: (p) => {
        const ws = byPeer.get(p);
        if (!ws) return;
        ws.serializeAttachment({ ...ws.deserializeAttachment(), gone: true });
        setTimeout(() => {
          try {
            ws.close(1000, "closed");   // under `wrangler dev` this close never reaches the machine: it closes on "closed" itself
          } catch {
            // already closed
          }
        }, CLOSE_DELAY_MS);
      },
    };
  }
}
