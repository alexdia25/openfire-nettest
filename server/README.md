# The room server

Players meet by **room code**: the host's game asks this server for a room and shows a five-letter code, and the others type it.
The server passes the WebRTC link codes (offers and answers) between the machines in a room, and nothing else. Once they are
linked, the match's traffic goes directly between the machines. Netplay stage N6,
[alexdia25/openfire#154](https://github.com/alexdia25/openfire/issues/154), wiki document 201.

One set of rules (`src/rooms.js`) in two homes:

| Home | File | For |
|---|---|---|
| Cloudflare Worker, one Durable Object per room | `src/worker.js`, `wrangler.toml` | the public server (Cloudflare's free plan) |
| Plain Node program | `src/node_server.mjs` | a machine of your own, and the checks |

## Run it here

```bash
npm ci
node src/node_server.mjs            # the Node server on ws://127.0.0.1:8787
npx wrangler dev                    # or the Worker, locally, on the same address
node test/server_test.mjs           # the server's own test (starts a Node server on a free port)
node test/server_test.mjs ws://127.0.0.1:8787   # the same test against a running server
```

A game finds the server through the project setting `openfire/netplay/room_server` (a `ws://` or `wss://` address). On the web,
`?server=<address>` in the page's address overrides it, and the Link play screen shows it and lets a player change it.

## Put it on Cloudflare

1. `npx wrangler login` (opens Cloudflare in a browser; a free account is enough).
2. `npx wrangler deploy`. It prints the Worker's address, `https://openfire-rooms.<your subdomain>.workers.dev`.
3. Set `openfire/netplay/room_server` in `project.godot` to the same address with `wss://`, and push: the next Pages build uses it.

## The protocol

A machine opens a WebSocket to `<server>/create` (it becomes peer 0, the host, of a new room) or `<server>/join/<code>` (the lowest
free peer, 1 to 3). Messages are JSON text; `src/rooms.js` lists them. Every machine already in a room is told when another comes
in, and makes it an offer, so every machine links to every other.

**Known:** under `wrangler dev`, a close the Worker starts on a hibernating WebSocket never reaches the machine. So a machine closes
its own connection when it is told the room is over, and the server's own close is only a backstop. Whether the deployed Worker
has the same behaviour is not yet checked.
