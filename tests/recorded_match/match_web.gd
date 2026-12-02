extends Node
## The recorded match's browser half (alexdia25/openfire#142, wiki document 194): the main scene of the "Replay" web export (its "replay"
## feature tag swaps the game's main scene for this one, project.godot). It replays the input log exported with it
## (res://tests/recorded_match/match_log.json, recorded by tests/match_check.gd -- --record) and hands the per-tick hashes to the page as
## `window.ofHashes` (one hex digest a line), where the engine's tools/ci/web_replay.mjs reads them; `window.ofError` says what went wrong.

const RM := preload("recorded_match.gd")
const LOG := "res://tests/recorded_match/match_log.json"


func _ready() -> void:
	await get_tree().process_frame   # one frame first, so the page's canvas is up and the console shows the start
	var t0 := Time.get_ticks_msec()
	var pack := RM.load_pack()
	var ilog := InputLog.load_from(LOG)
	if pack == null or ilog == null:
		_finish("", "the game's pack or %s did not load" % LOG)
		return
	var ticks := int(ilog.setup.get("ticks", RM.TICKS))
	var m := RM.new_match(pack, self, ilog, ticks)
	var out := RM.hashes(m[0], ticks)
	print("match_web: replayed %d ticks in %d ms: %s" % [out.size(), Time.get_ticks_msec() - t0, RM.summary(m[0])])
	RM.dispose(m)
	_finish("\n".join(out), "")


func _finish(hashes: String, error: String) -> void:
	if error != "":
		printerr("match_web: " + error)
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.ofError = %s; window.ofHashes = %s;" % [JSON.stringify(error), JSON.stringify(hashes)], true)
