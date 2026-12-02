# Save and restore on the game's own match (SimSnapshot, alexdia25/openfire#149, netplay stage N1, wiki document 196): the recorded match of
# tests/match_check.gd (four computer players on MAP01, every rule on) is recorded once; then a replay of it, every few ticks, takes a snapshot,
# runs ahead on random words, restores and runs the same ticks again on the real words. Every tick's state hash must equal the straight run's.
# The engine's tests/snapshot_check.gd does the same on its fixture. Run:
#   godot --headless --audio-driver Dummy --path . --script res://tests/rollback_check.gd
extends SceneTree

const DM := preload("res://tests/recorded_match/recorded_match.gd")
const EVERY := 7      # ticks between rollbacks
const AHEAD_MAX := 8  # a rollback re-runs 1 to this many ticks (a window of 8)


## A player's controls that hand back the log's words, or, while `guessing`, random words instead (the log still advances, as it would).
class GuessControls extends PlayerControls:
	var real: LoggedControls
	var guessing := false
	var rng := RandomNumberGenerator.new()

	func _init(r: LoggedControls, seed_value: int) -> void:
		real = r
		rng.seed = seed_value

	func poll() -> int:
		prev_word = word
		var w := real.poll()
		word = rng.randi() if guessing else w
		return word

	func read_word() -> int:
		return word


var _failures := 0


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_failures += 1


func _init() -> void:
	var pack := DM.load_pack()
	if pack == null:
		print("FAIL  the game's pack loads")
		quit(1)
		return
	var ticks := DM.TICKS
	if OS.get_environment("OF_SNAPSHOT_TICKS").is_valid_int():
		ticks = int(OS.get_environment("OF_SNAPSHOT_TICKS"))

	# --- the straight run
	var m := DM.new_match(pack, get_root(), null, ticks)
	var straight := DM.hashes(m[0], ticks)
	var ilog: InputLog = m[1]
	DM.dispose(m)

	# --- the same words, with rollbacks
	m = DM.new_match(pack, get_root(), ilog, ticks)
	var mc: MatchController = m[0]
	var guess := []
	for p in mc.slots.size():
		var ps: PlayerSlot = mc.slots[p]
		var g := GuessControls.new(ps.controls as LoggedControls, 1000 + p)
		guess.append(g)
		ps.controls = g
		if ps.vehicle != null:
			ps.vehicle.controls = g
	var first_bad := -1
	var rollbacks := 0
	var reran := 0
	var differed := 0   # rollbacks whose guessed run reached another state than the real one
	var take_us := 0
	var restore_us := 0
	var objects := 0
	var t := 0
	while t < ticks:
		if t % EVERY == 0 and t > 0:
			var ahead := mini(1 + (t / EVERY) % AHEAD_MAX, ticks - t)
			var t0 := Time.get_ticks_usec()
			var snap := SimSnapshot.take(mc)
			take_us += Time.get_ticks_usec() - t0
			objects = maxi(objects, snap.size())
			var held := guess.map(func(g): return [g.real.next, g.real.word, g.real.prev_word, g.word, g.prev_word])   # the controls are not sim state: the session keeps them
			for g in guess:
				g.guessing = true
			var guessed := ""
			for k in ahead:
				mc.step()
			guessed = SimHash.of_match(mc)["hash"]
			for g in guess:
				g.guessing = false
			t0 = Time.get_ticks_usec()
			snap.restore(mc)
			restore_us += Time.get_ticks_usec() - t0
			for p in guess.size():
				var h: Array = held[p]
				guess[p].real.next = h[0]
				guess[p].real.word = h[1]
				guess[p].real.prev_word = h[2]
				guess[p].word = h[3]
				guess[p].prev_word = h[4]
			rollbacks += 1
			reran += ahead
			if guessed != straight[t + ahead - 1]:
				differed += 1
			if mc.sim_tick != t:
				_check(false, "restore puts the tick back (%d, want %d)" % [mc.sim_tick, t])
				break
		mc.step()
		var h: String = SimHash.of_match(mc)["hash"]
		if h != straight[t] and first_bad < 0:
			first_bad = t
		t += 1
	_check(first_bad < 0, "%d ticks with %d rollbacks (%d re-run ticks; %d wrong guesses changed the state): every tick's hash equals the straight run's%s"
		% [ticks, rollbacks, reran, differed, "" if first_bad < 0 else " -- first difference after tick %d" % (first_bad + 1)])
	_check(differed > rollbacks / 2, "the guesses really were wrong: most guessed runs reached another state (%d of %d)" % [differed, rollbacks])
	print("cost: %d objects; take %.0f us, restore %.0f us on average" % [objects, take_us / float(maxi(rollbacks, 1)), restore_us / float(maxi(rollbacks, 1))])

	# --- one snapshot, restored twice; the objects are the same objects
	var snap := SimSnapshot.take(mc)
	var before: String = SimHash.of_match(mc)["hash"]
	var vehicles := mc.slots.map(func(ps): return ps.vehicle)
	for k in 30:
		mc.step()
	snap.restore(mc)
	var once: String = SimHash.of_match(mc)["hash"]
	for k in 30:
		mc.step()
	snap.restore(mc)
	_check(once == before and SimHash.of_match(mc)["hash"] == before, "a snapshot restores twice to the same state")
	var same := true
	for p in mc.slots.size():
		same = same and mc.slots[p].vehicle == vehicles[p]
	_check(same, "the vehicles are the same objects after a restore (a view drawing one still draws it)")
	DM.dispose(m)
	print("rollback_check: %s" % ("PASS" if _failures == 0 else "%d FAILED" % _failures))
	quit(_failures)
