// The room server's rules (netplay stage N6, alexdia25/openfire#154, wiki document 201), shared by its two homes: the plain Node server
// (node_server.mjs) and the Cloudflare Worker (worker.js). A room is a short code and up to MAX_PEERS machines. The server only passes
// the WebRTC link codes (offers and answers, openfire-engine's WebRtcTransport) between the machines in a room; once they are linked the
// match's traffic goes directly between them and never through here.
//
// A machine opens a WebSocket to
//   <server>/create          and becomes peer 0, the host, of a new room, or
//   <server>/join/<code>     and becomes the lowest free peer (1, 2, 3) of that room.
// Then, as JSON text messages:
//   server -> machine  {"t": "room", "code": "K7QMX", "peer": 1, "peers": [0]}   the room it is in, its number, who else is there
//                      {"t": "joined", "peer": 2}      a machine came in (every machine already there makes it a link code)
//                      {"t": "left", "peer": 2}        a joiner went
//                      {"t": "from", "peer": 0, "data": "OF1-..."}   another machine's message
//                      {"t": "error", "why": "no_room" | "full" | "bad_message" | "too_big" | "no_peer"}
//                      {"t": "closed"}                 the host went: the room is over (the machine closes its socket; the
//                                                      server closes it too, though the Worker's close may not arrive)
//                      {"t": "pong"}
//   machine -> server  {"t": "to", "peer": 0, "data": "OF1-..."}   pass this on
//                      {"t": "ping"}                   keeps a quiet connection open
// "no_room" and "full" end the connection; the others do not.

export const MAX_PEERS = 4;
export const CODE_LETTERS = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";   // no I, L, O, 0 or 1: nothing to misread
export const CODE_LENGTH = 5;
export const MAX_DATA = 16384;   // a link code is under 1 KB
export const MAX_MESSAGE = MAX_DATA + 256;
// After a last message ("error" that ends the connection, "closed"), the server waits this long before closing: a machine reads the
// message and closes first (Godot's WebSocketPeer drops what came in just before a close from the other side).
export const CLOSE_DELAY_MS = 2000;

/** A new room code. */
export function newCode(random = Math.random) {
  let c = "";
  for (let i = 0; i < CODE_LENGTH; i++) c += CODE_LETTERS[Math.floor(random() * CODE_LETTERS.length)];
  return c;
}

/** A typed code as the server keeps it (upper case, spaces and dashes dropped), or "" when it cannot be one. */
export function cleanCode(s) {
  const c = String(s || "").toUpperCase().replace(/[\s-]/g, "");
  if (c.length !== CODE_LENGTH) return "";
  for (const ch of c) if (!CODE_LETTERS.includes(ch)) return "";
  return c;
}

/** What a connection's path asks for: {kind: "create"} or {kind: "join", code}, or null. */
export function parsePath(pathname) {
  const parts = String(pathname || "").split("/").filter((p) => p !== "");
  if (parts.length === 1 && parts[0] === "create") return { kind: "create" };
  if (parts.length === 2 && parts[0] === "join") {
    const code = cleanCode(decodeURIComponent(parts[1]));
    return code ? { kind: "join", code } : null;
  }
  return null;
}

/** The peer number a joiner gets: the lowest free one after the host's, or -1 when the room is full. */
export function freePeer(taken) {
  for (let p = 1; p < MAX_PEERS; p++) if (!taken.includes(p)) return p;
  return -1;
}

// A room, as both homes hand it to the functions below: `peers` maps a peer number to a function that sends it one message (an object);
// `close(peer)` ends that machine's connection.

/** A machine came into `room` as `peer` (the host makes the room; a joiner is announced to everyone there). */
export function arrive(room, code, peer) {
  const others = [...room.peers.keys()].filter((p) => p !== peer).sort((a, b) => a - b);
  room.peers.get(peer)({ t: "room", code, peer, peers: others });
  for (const p of others) room.peers.get(p)({ t: "joined", peer });
}

/** A text message from `peer`. */
export function handle(room, peer, text) {
  const reply = room.peers.get(peer);
  if (typeof text !== "string" || text.length > MAX_MESSAGE) return reply({ t: "error", why: "too_big" });
  let m;
  try {
    m = JSON.parse(text);
  } catch {
    return reply({ t: "error", why: "bad_message" });
  }
  if (m === null || typeof m !== "object") return reply({ t: "error", why: "bad_message" });
  if (m.t === "ping") return reply({ t: "pong" });
  if (m.t !== "to" || !Number.isInteger(m.peer) || typeof m.data !== "string") return reply({ t: "error", why: "bad_message" });
  if (m.data.length > MAX_DATA) return reply({ t: "error", why: "too_big" });
  const to = room.peers.get(m.peer);
  if (!to || m.peer === peer) return reply({ t: "error", why: "no_peer" });
  to({ t: "from", peer, data: m.data });
}

/** `peer` went (its connection closed). The host going ends the room: true means the room is over. */
export function leave(room, peer) {
  room.peers.delete(peer);
  if (peer === 0) {
    for (const [p, send] of room.peers) {
      send({ t: "closed" });
      room.close(p);
    }
    room.peers.clear();
    return true;
  }
  for (const send of room.peers.values()) send({ t: "left", peer });
  return room.peers.size === 0;
}
