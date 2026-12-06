// The room server's own test (netplay stage N6, alexdia25/openfire#154, wiki document 201): machines as WebSockets, every rule of
// rooms.js checked through a real server.
//
//   node test/server_test.mjs                    starts the Node server (node_server.mjs) on a free port and tests it
//   node test/server_test.mjs ws://127.0.0.1:8787   tests a server already running there (the Worker under `wrangler dev`, say)
import { start } from "../src/node_server.mjs";
import { MAX_DATA } from "../src/rooms.js";

let failures = 0;
function check(ok, what) {
  console.log(`${ok ? "ok  " : "FAIL"}  ${what}`);
  if (!ok) failures++;
}

let base = process.argv[2];
let server = null;
if (!base) {
  server = await start(0);
  base = `ws://127.0.0.1:${server.port}`;
}
console.log(`testing ${base}`);

/** A machine: a WebSocket whose messages queue up for `next`. */
function machine(path) {
  const ws = new WebSocket(`${base}${path}`);
  const queue = [];
  const waiting = [];
  let closed = false;
  ws.addEventListener("message", (e) => {
    const m = JSON.parse(e.data);
    if (waiting.length) waiting.shift()(m);
    else queue.push(m);
  });
  // a refused handshake brings only "error" in Node's WebSocket, no "close"
  const ended = new Promise((resolve) => {
    const end = () => {
      closed = true;
      resolve(true);
      while (waiting.length) waiting.shift()(null);
    };
    ws.addEventListener("close", end);
    ws.addEventListener("error", end);
  });
  return {
    ws,
    ended,
    get closed() { return closed; },
    /** The next message, or null after `ms` (or once the socket closes). */
    next(ms = 3000) {
      if (queue.length) return Promise.resolve(queue.shift());
      if (closed) return Promise.resolve(null);
      return new Promise((resolve) => {
        const t = setTimeout(() => {
          waiting.splice(waiting.indexOf(done), 1);
          resolve(null);
        }, ms);
        const done = (m) => { clearTimeout(t); resolve(m); };
        waiting.push(done);
      });
    },
    send(m) { ws.send(typeof m === "string" ? m : JSON.stringify(m)); },
    close() { ws.close(); return ended; },
    /** Nothing more arrives within `ms`. */
    async quiet(ms = 300) { return (await this.next(ms)) === null; },
  };
}

const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const timeout = (p, ms) => Promise.race([p, new Promise((r) => setTimeout(() => r(false), ms))]);

// a room and two joiners
const host = machine("/create");
const made = await host.next();
check(made?.t === "room" && made.peer === 0 && same(made.peers, []) && /^[A-HJKMNP-Z2-9]{5}$/.test(made.code),
  `create: a room with a five-letter code, this machine peer 0 (${JSON.stringify(made)})`);
const code = made.code;

const a = machine(`/join/${code}`);
const aIn = await a.next();
check(aIn?.t === "room" && aIn.code === code && aIn.peer === 1 && same(aIn.peers, [0]), "join: the first joiner is peer 1 and sees the host");
check(same(await host.next(), { t: "joined", peer: 1 }), "the host hears of it");

const typed = `${code.slice(0, 2).toLowerCase()}-${code.slice(2).toLowerCase()}`;
const b = machine(`/join/${encodeURIComponent(typed)}`);
const bIn = await b.next();
check(bIn?.peer === 2 && same(bIn.peers, [0, 1]), `a code typed in lower case with a dash ("${typed}") finds the room: peer 2, sees 0 and 1`);
check(same(await host.next(), { t: "joined", peer: 2 }) && same(await a.next(), { t: "joined", peer: 2 }),
  "everyone already there hears of the new machine (each makes it a link code)");

// passing messages along
a.send({ t: "to", peer: 0, data: "OF1-answer" });
check(same(await host.next(), { t: "from", peer: 1, data: "OF1-answer" }), "a message to the host arrives, with who sent it");
host.send({ t: "to", peer: 2, data: "OF1-offer" });
a.send({ t: "to", peer: 2, data: "OF1-offer-from-1" });
const got = [await b.next(), await b.next()];
check(got.some((m) => same(m, { t: "from", peer: 0, data: "OF1-offer" })) && got.some((m) => same(m, { t: "from", peer: 1, data: "OF1-offer-from-1" })),
  "joiner to joiner too (the machines link to each other, not only to the host)");
check(await host.quiet() && await a.quiet(), "nobody else gets it");

// what the server refuses
host.send({ t: "to", peer: 0, data: "x" });
check((await host.next())?.why === "no_peer", "to itself: no_peer");
host.send({ t: "to", peer: 3, data: "x" });
check((await host.next())?.why === "no_peer", "to a machine not there: no_peer");
host.send("not json");
check((await host.next())?.why === "bad_message", "not JSON: bad_message");
host.send({ t: "shout" });
check((await host.next())?.why === "bad_message", "an unknown kind: bad_message");
host.send({ t: "to", peer: 1, data: "x".repeat(MAX_DATA + 1) });
check((await host.next())?.why === "too_big" && await a.quiet(), "a message over the limit: too_big, not passed on");
host.send({ t: "ping" });
check(same(await host.next(), { t: "pong" }), "ping: pong");
check(!host.closed, "none of that ends the connection");

// a full room, a room that is not there
const c = machine(`/join/${code}`);
check((await c.next())?.peer === 3, "a third joiner is peer 3");
await host.next(); await a.next(); await b.next();
const d = machine(`/join/${code}`);
check(same(await d.next(), { t: "error", why: "full" }) && await timeout(d.ended, 5000), "a fifth machine: full, and its connection ends");
const nowhere = machine(`/join/${code === "AAAAA" ? "BBBBB" : "AAAAA"}`);
check(same(await nowhere.next(), { t: "error", why: "no_room" }) && await timeout(nowhere.ended, 5000), "a code that is no room: no_room, and the connection ends");
const wrong = machine("/somewhere");
check(await timeout(wrong.ended, 5000) && (await wrong.next(100)) === null, "any other address: no WebSocket");

// leaving
await a.close();
check(same(await host.next(), { t: "left", peer: 1 }) && same(await b.next(), { t: "left", peer: 1 }) && same(await c.next(), { t: "left", peer: 1 }),
  "a joiner goes: everyone hears");
const e = machine(`/join/${code}`);
check((await e.next())?.peer === 1, "the next joiner takes the free number (1)");
await host.next(); await b.next(); await c.next();
await host.close();
check(same(await b.next(), { t: "closed" }) && same(await e.next(), { t: "closed" }), "the host goes: everyone hears the room is over");
if (server) {
  check(await timeout(Promise.all([b.ended, c.ended, e.ended]), 5000), "and the server ends their connections");
} else {
  // the Worker's close of a hibernating WebSocket does not reach the machine under `wrangler dev` (wiki document 201): the machines close
  console.log("      (a server not started here: the machines close their own connections on \"closed\")");
  await Promise.all([b.close(), c.close(), e.close()]);
}
const late = machine(`/join/${code}`);
check(same(await late.next(), { t: "error", why: "no_room" }), "the room is gone");

// two rooms do not mix
const h1 = machine("/create");
const h2 = machine("/create");
const r1 = await h1.next();
const r2 = await h2.next();
check(r1.code !== r2.code, "two rooms get two codes");
const j1 = machine(`/join/${r1.code}`);
await j1.next();
check(same(await h1.next(), { t: "joined", peer: 1 }) && await h2.quiet(), "a joiner of one room is not heard in the other");
await Promise.all([h1.close(), h2.close(), j1.ended]);

if (server) await server.close();
console.log(`server_test: ${failures === 0 ? "PASS" : `${failures} FAILED`}`);
process.exit(failures === 0 ? 0 : 1);
