# The game's recorded match (alexdia25/openfire#142, wiki document 194): four computer players on MAP01, every rule on (tests/recorded_match).
#   - the match is a real one: the vehicles drive and shoot, and it ends by a rule;
#   - its input log, replayed in this process, gives the recording's state hash on every tick;
#   - and so does a replay in a second Godot process, from the log saved to disk.
#   - and so does the log played through four rollback sessions over a bad loopback network (tests/recorded_match/session_replay.gd,
#     netplay stage N2, openfire#150, wiki document 197): every peer's every confirmed tick.
# The CI workflow records it on Linux and replays the log on Windows and in a browser too, straight and through the sessions
# (.github/workflows/web.yml).
#
# Run:            godot --headless --audio-driver Dummy --path . --script res://tests/match_check.gd
# Record only:    ... -- --record <log.json> <hashes.txt>     (the log and one hex digest a tick)
# Replay a log:   ... -- --child <log.json> <hashes.txt>
# Through sessions: ... -- --session <log.json> <hashes.txt>   (peer 0's confirmed hashes; "desync" where a peer differs)
# OF_MATCH_TICKS=<n> plays fewer ticks (a quicker look).
extends SceneTree

const RM := preload("res://tests/recorded_match/recorded_match.gd")
const SR := preload("res://tests/recorded_match/session_replay.gd")

const SESSION_TICKS := 1500   # the whole check plays this much of it through the sessions (each peer hashes every tick)

var _failures := 0
var _pack: Pack
var _ticks := RM.TICKS


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_failures += 1


func _init() -> void:
	_pack = RM.load_pack()
	if _pack == null:
		print("FAIL  the game's pack loads")
		quit(1)
		return
	if OS.get_environment("OF_MATCH_TICKS").is_valid_int():
		_ticks = int(OS.get_environment("OF_MATCH_TICKS"))
	var args := OS.get_cmdline_user_args()
	if args.size() >= 3 and args[0] == "--record":
		quit(_record(args[1], args[2]))
		return
	if args.size() >= 3 and args[0] == "--child":
		quit(_child(args[1], args[2]))
		return
	if args.size() >= 3 and args[0] == "--session":
		quit(_session(args[1], args[2]))
		return
	_whole_check()
	print("match_check: %d failure(s)" % _failures)
	quit(_failures)


func _whole_check() -> void:
	var t0 := Time.get_ticks_msec()
	var m := RM.new_match(_pack, get_root(), null, _ticks)
	var mc: MatchController = m[0]
	var last := []
	var moving := []   # per player: the ticks its vehicle moved on
	for ps in mc.slots:
		last.append(null)
		moving.append(0)
	var shots := 0
	var recorded := PackedStringArray()
	for i in _ticks:
		mc.step()
		shots += mc._projectiles.size()
		for p in mc.slots.size():
			var v: Vehicle = mc.slots[p].vehicle
			var at: Variant = v.pos_fx if v != null else null
			if at != null and last[p] != null and at != last[p]:
				moving[p] += 1
			last[p] = at
		recorded.append(SimHash.of_match(mc)["hash"])
	print("recorded %d ticks in %d ms: %s" % [_ticks, Time.get_ticks_msec() - t0, RM.summary(mc)])
	_check(mc.slots.size() == 4 and mc.sides_in_play == [0, 1, 2, 3], "four computer players, one on each side (%s)" % [mc.sides_in_play])
	_check(mc.rule_flag and mc.score_limit == RM.SCORE_LIMIT and mc.time_limit_ticks == RM.TIME_LIMIT_MINUTES * MatchController.TICKS_PER_MINUTE,
		"the flag, score and time rules are all on")
	_check(moving.all(func(n): return n > 100), "every computer player drove (ticks moving: %s)" % [moving])
	_check(shots > 0, "shells flew (%d shell-ticks)" % shots)
	if _ticks >= RM.TICKS:
		_check(mc.match_finished, "a rule ended the match")
	var ilog: InputLog = m[1]
	RM.dispose(m)

	var again := RM.new_match(_pack, get_root(), ilog, _ticks)
	_compare("a replay in this process", recorded, RM.hashes(again[0], _ticks))
	RM.dispose(again)

	var dir := ProjectSettings.globalize_path("user://match_check")
	DirAccess.make_dir_recursive_absolute(dir)
	var log_path := dir.path_join("match_log.json")
	var out_path := dir.path_join("child.txt")
	ilog.save(log_path)
	DirAccess.remove_absolute(out_path)
	var output := []
	var rc := OS.execute(OS.get_executable_path(), ["--headless", "--audio-driver", "Dummy", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tests/match_check.gd", "--", "--child", log_path, out_path], output, true)
	_check(rc == 0, "the second process ran (exit %d)" % rc)
	_compare("a replay in a second process", recorded, FileAccess.get_file_as_string(out_path).split("\n", false))

	var n := mini(_ticks, SESSION_TICKS)   # the CI workflow plays all of it (--session)
	var st := SR.straight(_pack, get_root(), ilog, n)
	var res := SR.run(_pack, get_root(), ilog, st[0], n)
	print(SR.describe(res, st[1]))
	_compare("through %d rollback sessions" % SR.PEERS, recorded.slice(0, n), res["hashes"])
	var wrong := 0
	for s in res["stats"]:
		wrong += s["wrong_guesses"]
	_check(wrong > 0, "the sessions guessed wrong and rolled back (%d times)" % wrong)


func _compare(what: String, a: PackedStringArray, b: PackedStringArray) -> void:
	var first := -1
	for i in mini(a.size(), b.size()):
		if a[i] != b[i]:
			first = i
			break
	if first < 0 and a.size() != b.size():
		first = mini(a.size(), b.size())
	_check(first < 0, "%s: all %d ticks agree%s" % [what, a.size(), "" if first < 0 else " -- first difference at tick %d" % first])


func _child(log_path: String, out_path: String) -> int:
	var ilog := InputLog.load_from(log_path)
	if ilog == null:
		return 2
	var ticks := int(ilog.setup.get("ticks", _ticks))
	var m := RM.new_match(_pack, get_root(), ilog, ticks)
	var out := RM.hashes(m[0], ticks)
	RM.dispose(m)
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		return 3
	f.store_string("\n".join(out))
	return 0


func _session(log_path: String, out_path: String) -> int:
	var ilog := InputLog.load_from(log_path)
	if ilog == null:
		return 2
	var ticks := int(ilog.setup.get("ticks", _ticks))
	var st := SR.straight(_pack, get_root(), ilog, ticks)
	var res := SR.run(_pack, get_root(), ilog, st[0], ticks)
	print(SR.describe(res, st[1]))
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		return 3
	f.store_string("\n".join(res["hashes"]))
	return 0


func _record(log_path: String, out_path: String) -> int:
	var m := RM.new_match(_pack, get_root(), null, _ticks)
	var out := RM.hashes(m[0], _ticks)
	print("recorded %d ticks: %s" % [out.size(), RM.summary(m[0])])
	var ilog: InputLog = m[1]
	RM.dispose(m)
	if not ilog.save(log_path):
		return 2
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		return 3
	f.store_string("\n".join(out))
	return 0
