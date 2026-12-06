// The room server as a plain Node program (netplay stage N6, alexdia25/openfire#154, wiki document 201): for a machine of your own, and
// for the checks. The rules are rooms.js's; the Cloudflare Worker (worker.js) is the same server in another home.
//
//   node src/node_server.mjs [port, default 8787] [host, default 127.0.0.1]
//
// It speaks plain ws://. Behind TLS (a reverse proxy) it is wss://, which a game served over https needs.
import { createServer } from "node:http";
import { WebSocketServer } from "ws";
import { CLOSE_DELAY_MS, MAX_MESSAGE, arrive, freePeer, handle, leave, newCode, parsePath } from "./rooms.js";

/** Starts a server; resolves to {port, close()}. */
export function start(port = 8787, host = "127.0.0.1") {
  const rooms = new Map();   // code -> {peers: Map(peer -> send), sockets: Map(peer -> ws), close(peer)}
  const http = createServer((req, res) => {
    res.writeHead(req.url === "/" ? 200 : 404, { "content-type": "text/plain" });
    res.end(req.url === "/" ? "openfire room server\n" : "not found\n");
  });
  const wss = new WebSocketServer({ noServer: true, maxPayload: MAX_MESSAGE });

  http.on("upgrade", (req, socket, head) => {
    const want = parsePath(new URL(req.url, "http://x").pathname);
    if (!want) {
      socket.end("HTTP/1.1 404 Not Found\r\n\r\n");
      return;
    }
    wss.handleUpgrade(req, socket, head, (ws) => welcome(ws, want));
  });

  function welcome(ws, want) {
    const send = (m) => ws.readyState === ws.OPEN && ws.send(JSON.stringify(m));
    let code;
    let peer;
    if (want.kind === "create") {
      do code = newCode(); while (rooms.has(code));
      const sockets = new Map();
      rooms.set(code, { peers: new Map(), sockets, close: (p) => later(sockets.get(p)) });
      peer = 0;
    } else {
      code = want.code;
      const r = rooms.get(code);
      if (!r || !r.peers.has(0)) return refuse(ws, "no_room");
      peer = freePeer([...r.peers.keys()]);
      if (peer < 0) return refuse(ws, "full");
    }
    const room = rooms.get(code);
    room.peers.set(peer, send);
    room.sockets.set(peer, ws);
    arrive(room, code, peer);
    ws.on("message", (data, isBinary) => handle(room, peer, isBinary ? null : data.toString()));
    ws.on("close", () => {
      if (room.sockets.get(peer) !== ws) return;
      room.sockets.delete(peer);
      if (leave(room, peer)) rooms.delete(code);
    });
  }

  function refuse(ws, why) {
    ws.send(JSON.stringify({ t: "error", why }));
    later(ws);
  }

  function later(ws) {
    if (ws) setTimeout(() => ws.close(), CLOSE_DELAY_MS).unref();
  }

  return new Promise((resolve) => {
    http.listen(port, host, () => resolve({
      port: http.address().port,
      rooms,
      close: () => new Promise((done) => {
        for (const c of wss.clients) c.terminate();
        http.close(() => done());
      }),
    }));
  });
}

if (import.meta.url === `file://${process.argv[1]}` || import.meta.url.endsWith(process.argv[1]?.replaceAll("\\", "/"))) {
  const s = await start(Number(process.argv[2] || 8787), process.argv[3] || "127.0.0.1");
  console.log(`openfire room server on ws://${process.argv[3] || "127.0.0.1"}:${s.port}`);
}
