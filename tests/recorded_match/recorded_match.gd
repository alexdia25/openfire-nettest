extends RefCounted
## The game's recorded match (alexdia25/openfire#142, wiki document 194): four computer players, one on each side of MAP01, set up the way the
## side-pick screen sets up a match (MatchSetup), with the flag, a score limit and a time limit all on. A desktop run records it (its input
## log and its per-tick state hashes); fresh runs on Linux, Windows and in a browser replay the log and must give the same hashes, so the
## game's own pack, maps and vehicles turn the same input words into the same match everywhere, which is what netplay relies on. Shared by
## the desktop check (tests/match_check.gd) and the browser replay (match_web.gd).

const LEVEL := "MAP01"
const SEED := 20261202        # the match's own dice, and the global generator's for the computer players
const SKILL := "normal"       # computers that drive, aim and shoot (the pack's default, easy, mostly wanders)
const TIME_LIMIT_MINUTES := 1
const TICKS := 4000           # the minute's 3750 ticks and a little more: the time rule ends the match unless a side wins first
const SCORE_LIMIT := 10


## The game's pack as the game loads it; null when it does not load.
static func load_pack() -> Pack:
	return ModLoader.load_game_pack("", [])


## The setup: a computer row on each side the map has, every rule on, knock-outs on (four sides), the rest the host defaults.
static func match_setup(pack: Pack) -> MatchSetup:
	var lv := LevelData.new()
	lv.load_from(pack.level_dir(LEVEL))
	var ms := MatchSetup.new()
	ms.rows = []
	ms.choose_level(lv, LEVEL)
	for side in MatchSetup.level_sides(lv):
		ms.add_computer(SKILL)
		ms.rows[-1]["side"] = side
	ms.rule_flag = true
	ms.score_limit = SCORE_LIMIT
	ms.time_limit_minutes = TIME_LIMIT_MINUTES
	ms.flag_capture_knocks_out = true
	return ms


## A fresh match under `parent`. With `replay`, the players' words come from the log; otherwise the computer players play and their words
## are recorded. Returns [match, log].
static func new_match(pack: Pack, parent: Node, replay: InputLog, ticks: int) -> Array:
	seed(SEED)
	var level := LevelData.new()
	level.load_from(pack.level_dir(LEVEL))
	var root := Node2D.new()
	parent.add_child(root)
	var mc := MatchController.new()
	match_setup(pack).apply(mc)
	mc.match_seed = int(replay.setup.get("match_seed", -1)) if replay != null else SEED   # the seed travels with the words, as in a handshake
	root.add_child(mc)
	mc.setup(pack, level, pack.pack_dir, root)
	var ilog := InputLog.attach(mc, replay)
	ilog.setup.merge({"level": LEVEL, "ai_skill": SKILL, "seed": SEED, "ticks": ticks})
	return [mc, ilog]


## Each tick's state digest (SimHash) over `ticks` ticks of the match's own fixed step.
static func hashes(mc: MatchController, ticks: int) -> PackedStringArray:
	var out := PackedStringArray()
	for i in ticks:
		mc.step()
		out.append(SimHash.of_match(mc)["hash"])
	return out


## What happened, for the log: who won or the time, each side's points, the vehicles left.
static func summary(mc: MatchController) -> String:
	var scores := []
	for s in mc.sides_in_play:
		scores.append("side %d: %d" % [s, mc.side_scores[s]])
	return "tick %d, %s, winner %d, out %s, %s" % [mc.sim_tick, "finished" if mc.match_finished else "running", mc.winner_idx, mc.sides_out,
		", ".join(scores)]


static func dispose(m: Array) -> void:
	var mc: MatchController = m[0]
	var root := mc.world
	root.get_parent().remove_child(root)
	root.free()
