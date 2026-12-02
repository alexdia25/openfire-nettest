extends Node
## The recorded match's browser half (alexdia25/openfire#142, wiki document 194): the main scene of the "Replay" web export (its "replay"
## feature tag swaps the game's main scene for this one, project.godot). It replays the input log exported with it
## (res://tests/recorded_match/match_log.json, recorded by tests/match_check.gd -- --record) and hands the per-tick hashes to the page as
## `window.ofHashes` (one hex digest a line), where the engine's tools/ci/web_replay.mjs reads them; `window.ofError` says what went wrong.
##
## Since netplay stage N2 (openfire#150, wiki document 197) it also plays the log through four rollback sessions (session_replay.gd):
## `window.ofSessionHashes` (peer 0's confirmed hashes, "desync" where a peer differs), and `window.ofTimings` (JSON: what a tick, a snapshot,
## a restore and a hash cost in the browser, and what the sessions did). The hashes are handed over last: web_replay.mjs waits for them.

const RM := preload("recorded_match.gd")
const SR := preload("session_replay.gd")
const LOG := "res://tests/recorded_match/match_log.json"


func _ready() -> void:
	var net := str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('net') || ''", true)) if OS.has_feature("web") else ""
	if net == "host" or net == "join":   # one of two pages linked by WebRTC (net_pair.gd, netplay N3)
		var pair: Node = load("res://tests/recorded_match/net_pair.gd").new()
		pair.role = net
		add_child(pair)
		return
	await get_tree().process_frame   # one frame first, so the page's canvas is up and the console shows the start
	var t0 := Time.get_ticks_msec()
	var pack := RM.load_pack()
	var ilog := InputLog.load_from(LOG)
	if pack == null or ilog == null:
		_finish("", "", {}, "the game's pack or %s did not load" % LOG)
		return
	var ticks := int(ilog.setup.get("ticks", RM.TICKS))
	var m := RM.new_match(pack, self, ilog, ticks)
	var out := RM.hashes(m[0], ticks)
	print("match_web: replayed %d ticks in %d ms: %s" % [out.size(), Time.get_ticks_msec() - t0, RM.summary(m[0])])
	RM.dispose(m)
	await get_tree().process_frame
	var st := SR.straight(pack, self, ilog, ticks)
	var res := SR.run(pack, self, ilog, st[0], ticks)
	print("match_web: " + SR.describe(res, st[1]))
	var timings: Dictionary = st[1].duplicate()
	timings["session"] = {"ms": res["ms"], "frames": res["frames"], "packets": res["packets"], "lost": res["lost"], "peers": res["stats"]}
	_finish("\n".join(out), "\n".join(res["hashes"]), timings, "")


func _finish(hashes: String, session_hashes: String, timings: Dictionary, error: String) -> void:
	if error != "":
		printerr("match_web: " + error)
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.ofError = %s; window.ofSessionHashes = %s; window.ofTimings = %s; window.ofHashes = %s;" % [
			JSON.stringify(error), JSON.stringify(session_hashes), JSON.stringify(JSON.stringify(timings)), JSON.stringify(hashes)], true)
