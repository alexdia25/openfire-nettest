# openfire-nettest

A small 2-4 player vehicle battle on [openfire-engine](https://github.com/alexdia25/openfire-engine), and the test bed
for its netplay. Its design is the openfire wiki's
[document 188](https://github.com/alexdia25/openfire/wiki/188-mod-tool-10-the-netplay-test-game); the work is tracked
in [alexdia25/openfire#143](https://github.com/alexdia25/openfire/issues/143).

All of the game's pictures, sounds and maps are made by hand with the engine's mod tool. Nothing here comes from
Return Fire or any other game. "openfire-nettest" is a working title.

**Play it:** the web build of `main` is published to this repo's GitHub Pages.

## Working on it

The engine's repo is private: cloning the submodule needs access to it. CI fetches it with a read-only deploy key
(the `ENGINE_DEPLOY_KEY` secret).

```bash
git clone --recurse-submodules https://github.com/alexdia25/openfire-nettest.git
cd openfire-nettest
git config push.recurseSubmodules check
```

- **Run the game:** `godot --path . --audio-driver Dummy` (Godot 4.7).
- **The mod tool:** `godot --path . res://addons/openfire_engine/editor/editor_main.tscn`, then **Open...** on
  `packs/nettest`. The pack is the game's own content (`packs/base_pack_editable` in `project.godot`), so the tool
  edits it in place. Commit what it writes.
- **Checks:** `tools/run_checks.sh` runs the game's own (`tests/*.gd`); the engine's run from
  `addons/openfire_engine/tools/run_tests.sh`.
- **Windows program:** `tools/windows_export.sh` writes `export/windows/` (keep the files together). It fetches Godot's WebRTC extension
  (`tools/fetch_webrtc.sh`), so desktop players use the same room codes as browsers and can meet them. Everyone needs the same build.
- **Web build:** `tools/web_export.sh` writes `export/web/` (needs Godot's web export templates). Serve the folder over
  http and open `index.html`. CI does the same on every push and publishes `main`.
- **The recorded match:** `tests/match_check.gd` plays four computer players on MAP01 with every rule on and replays its input log;
  every tick's state hash must agree. CI records it on Linux and replays it on Windows and in a browser (`tools/replay_export.sh`).
- **The room server:** players meet by room code through `server/`, a Cloudflare Worker (or a plain Node program). Its
  address is the project setting `openfire/netplay/room_server` (deployed 2026-12-26); `server/README.md` says how to run and deploy it.
  `tests/signal_check.gd` runs it, so the checks need Node and `npm ci --prefix server`.
- **No Return Fire inside:** `tools/check_assets.sh` checks the build against the fingerprints of Return Fire's assets
  (kept in the openfire repo, hashes only) and fails on any match; CI runs it before publishing.

## How it is put together

| What | Where |
|---|---|
| The engine (a submodule, pinned) | `addons/openfire_engine/` |
| The game's pack: everything the game is | `packs/nettest/` (`packs/.gdignore` keeps the editor from importing it) |
| Putting the pack into an export | `addons/nettest_export/plugin.gd` |
| The game's checks | `tests/`, run by `tools/run_checks.sh` |
| The web build and its publishing | `export_presets.cfg` ("Web"), `tools/web_export.sh`, `.github/workflows/web.yml` |
| The recorded match and its replays | `tests/match_check.gd`, `tests/recorded_match/`, `tools/replay_export.sh` |
| Proving the build holds no Return Fire asset | `tools/check_assets.sh` (the engine's `tools/asset_prints.gd`) |
| The Windows program and its checks | `export_presets.cfg` ("Windows"), `tools/windows_export.sh`, `tools/desktop_pair.sh`, `tools/ci/cross_pair.mjs` |
| The room server (room codes for Link play) | `server/` (its own README), `tests/signal_check.gd` |

To update the engine: `git submodule update --remote addons/openfire_engine`, run the checks, commit the new pointer.
