extends RefCounted
## The recorded match played through rollback sessions (alexdia25/openfire#150, netplay stage N2, wiki document 197). Four peers in one
## process, each typing one player's recorded words tick by tick, joined by a bad loopback network (LoopbackNet: packets delayed, reordered,
## lost and doubled, from a fixed seed) and running with an input delay and a rollback window. Every peer's every confirmed tick must hash
## the same as the recording: the CI workflow runs it on Linux, on Windows and in a browser. Also measures what netplay costs on the
## machine it runs on: a tick, a snapshot, a restore and a hash of this four-player match.

const RM := preload("recorded_match.gd")
const PEERS := 4
const DELAY := 2              # input delay, ticks
const WINDOW := 8             # rollback window, ticks
const NET := [150, 0, 6, 0.15, 0.05]   # LoopbackNet: seed, delay 0-6 frames, 15% lost, 5% doubled
const FRAME_SEED := 1500      # each peer's frame times jitter between 10 and 24 ms
const MEASURE_EVERY := 10     # a snapshot and a restore every this many ticks while measuring


## The controls of a straight replay, noting each word under the tick it was polled in: the log is by poll, the session by tick.
class TickTap extends PlayerControls:
	var real: PlayerControls
	var mc: MatchController
	var by_tick := {}

	func _init(r: PlayerControls, m: MatchController) -> void:
		real = r
		mc = m

	func poll() -> int:
		prev_word = word
		word = real.poll()
		by_tick[mc.sim_tick] = word
		return word

	func read_word() -> int:
		return word


## Replays `ilog` straight for `ticks` ticks: each player's words by tick, and what a tick, a snapshot, a restore and a hash cost (average
## microseconds) in this four-player match. Returns [words, timings].
static func straight(pack: Pack, parent: Node, ilog: InputLog, ticks: int) -> Array:
	var m := RM.new_match(pack, parent, ilog, ticks)
	var mc: MatchController = m[0]
	var taps := []
	for ps in mc.slots:
		var tap := TickTap.new(ps.controls, mc)
		taps.append(tap)
		ps.controls = tap
		if ps.vehicle != null:
			ps.vehicle.controls = tap
	var step_us := 0
	var take_us := 0
	var restore_us := 0
	var hash_us := 0
	var saves := 0
	var objects := 0
	for i in ticks:
		var t0 := Time.get_ticks_usec()
		mc.step()
		step_us += Time.get_ticks_usec() - t0
		if i % MEASURE_EVERY == 0:
			t0 = Time.get_ticks_usec()
			var snap := SimSnapshot.take(mc)
			take_us += Time.get_ticks_usec() - t0
			t0 = Time.get_ticks_usec()
			snap.restore(mc)
			restore_us += Time.get_ticks_usec() - t0
			t0 = Time.get_ticks_usec()
			SimHash.of_match(mc)
			hash_us += Time.get_ticks_usec() - t0
			objects = maxi(objects, snap.size())
			saves += 1
	RM.dispose(m)
	var timings := {"ticks": ticks, "tick_us": step_us / maxi(ticks, 1), "snapshot_us": take_us / maxi(saves, 1),
		"restore_us": restore_us / maxi(saves, 1), "hash_us": hash_us / maxi(saves, 1), "objects": objects}
	return [taps.map(func(t): return t.by_tick), timings]


## The words of `ilog` played through PEERS sessions for `ticks` ticks. Returns {"hashes": peer 0's confirmed hash of ticks 1..ticks (a
## "desync" line where any peer differs from it), "stats": what the sessions did, "ms": how long it took}.
static func run(pack: Pack, parent: Node, ilog: InputLog, words: Array, ticks: int) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	var net := LoopbackNet.new(NET[0], NET[1], NET[2], NET[3], NET[4])
	var owners := []
	for p in words.size():
		owners.append(p % PEERS)
	var matches := []
	var sessions := []
	for q in PEERS:
		var m := RM.new_match(pack, parent, ilog, ticks)
		matches.append(m)
		var s := NetSession.new(m[0], net.link(q), q, PEERS, owners, owners.map(func(_o): return false))
		s.input_delay = DELAY
		s.window = WINDOW
		s.hash_every = 1
		for p in owners.size():
			if owners[p] == q:
				var w: Dictionary = words[p]
				s.local_input[p] = func(t: int) -> int: return int(w.get(t, 0))
		s.start()
		sessions.append(s)
	var jitter := RandomNumberGenerator.new()
	jitter.seed = FRAME_SEED
	var frames := 0
	while frames < ticks * 4:
		var done := true
		for s in sessions:
			done = done and s.confirmed >= ticks
		if done:
			break
		for s in sessions:
			s.frame(jitter.randf_range(0.010, 0.024))
		net.advance()
		frames += 1
	var out := PackedStringArray()
	for t in range(1, ticks + 1):
		var h: String = sessions[0].hashes.get(t, "missing")
		for s in sessions:
			if s.hashes.get(t, "missing") != h:
				h = "desync"
		out.append(h)
	var stats := []
	for s in sessions:
		stats.append({"peer": s.me, "confirmed": s.confirmed, "restores": s.restores, "wrong_guesses": s.mispredictions,
			"guessed": s.guessed_ticks, "rerun": s.rerun_ticks, "stalled": s.stalled_ticks, "max_frame_ticks": s.max_frame_ticks,
			"desyncs": s.desyncs.size()})
	for m in matches:
		RM.dispose(m)
	return {"hashes": out, "stats": stats, "frames": frames, "packets": net.sent, "lost": net.lost, "ms": Time.get_ticks_msec() - t0}


## One line for a log.
static func describe(res: Dictionary, timings: Dictionary) -> String:
	var restores := 0
	var wrong := 0
	var rerun := 0
	var most := 0
	for s in res["stats"]:
		restores += s["restores"]
		wrong += s["wrong_guesses"]
		rerun += s["rerun"]
		most = maxi(most, s["max_frame_ticks"])
	return ("session replay: %d peers, delay %d, window %d: %d ticks in %d frames, %d ms; %d restores (%d wrong guesses), %d re-run ticks, at "
		+ "most %d ticks a frame; %d packets, %d lost | costs: tick %d us, snapshot %d us, restore %d us, hash %d us (%d objects)") % [PEERS,
		DELAY, WINDOW, res["hashes"].size(), res["frames"], res["ms"], restores, wrong, rerun, most, res["packets"], res["lost"],
		timings["tick_us"], timings["snapshot_us"], timings["restore_us"], timings["hash_us"], timings["objects"]]
