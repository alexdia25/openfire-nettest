extends Node
## One of two browser pages that play the recorded match over a real WebRTC link (alexdia25/openfire#151, netplay stage N3, wiki document
## 198). The "Replay" export's page runs this instead of the replay when its address says `?net=host` or `?net=join` (match_web.gd); the
## engine's tools/ci/web_pair.mjs opens both and swaps their link codes (window.ofLinkCode -> the other page's window.ofRemoteCode).
## Once linked, each page plays the match under a NetSession: the host types players 1 and 2's recorded words, the joiner players 3 and 4's,
## tick by tick; every confirmed tick is hashed. After TICKS confirmed ticks the page hands the hashes over (window.ofNetHashes), which must
## equal the recording's and the other page's. `window.ofError` says what went wrong.

const RM := preload("recorded_match.gd")
const SR := preload("session_replay.gd")
const LOG := "res://tests/recorded_match/match_log.json"
const TICKS := 600            # ten seconds of play
const OWNERS := [0, 0, 1, 1]  # the host types players 1 and 2, the joiner 3 and 4

var role := "host"
var transport := WebRtcTransport.new()
var session: NetSession
var _pack: Pack
var _ilog: InputLog
var _words: Array = []
var _answered := false
var _done := false
var _t0 := 0


func _ready() -> void:
	await get_tree().process_frame
	_pack = RM.load_pack()
	_ilog = InputLog.load_from(LOG)
	if _pack == null or _ilog == null:
		_js("window.ofError = %s;" % JSON.stringify("the game's pack or the log did not load"))
		return
	_words = SR.straight(_pack, self, _ilog, TICKS)[0]
	transport.ice_servers = []   # two pages on one machine: their own addresses are enough
	transport.code_ready.connect(func(_peer: int, code: String):
		print("net_pair %s: link code ready (%d characters)" % [role, code.length()])
		_js("window.ofLinkCode = %s;" % JSON.stringify(code)))
	transport.peer_connected.connect(func(peer: int): _start(peer))
	if role == "host":
		transport.offer(1)
	print("net_pair %s: waiting for the link" % role)


func _process(_delta: float) -> void:
	if session == null:
		transport.poll()
		if not _answered:
			var code := str(_js("window.ofRemoteCode || ''"))
			if code != "":
				_answered = true
				var ok := transport.accept(code) if role == "join" else transport.finish(code)
				if not ok:
					_js("window.ofError = %s;" % JSON.stringify("the other page's code was refused: " + transport.error))
		return
	if not _done and session.confirmed >= TICKS:
		_done = true
		var out := PackedStringArray()
		for t in range(1, TICKS + 1):
			out.append(String(session.hashes.get(t, "missing")))
		print("net_pair %s: %d ticks confirmed in %d ms; %d restores (%d wrong guesses), %d guessed, %d stalled, %d desyncs" % [role, TICKS,
			Time.get_ticks_msec() - _t0, session.restores, session.mispredictions, session.guessed_ticks, session.stalled_ticks, session.desyncs.size()])
		_js("window.ofNetHashes = %s;" % JSON.stringify("\n".join(out)))


func _start(peer: int) -> void:
	if session != null:
		return
	print("net_pair %s: linked to peer %d" % [role, peer])
	var m := RM.new_match(_pack, self, _ilog, TICKS)
	var mc: MatchController = m[0]
	var me := 0 if role == "host" else 1
	session = NetSession.new(mc, transport, me, 2, OWNERS, [false, false, false, false])
	session.hash_every = 1
	for p in OWNERS.size():
		if OWNERS[p] == me:
			var w: Dictionary = _words[p]
			session.local_input[p] = func(t: int) -> int: return int(w.get(t, 0))
	session.start()   # from here the match's own _process hands the session each frame
	_t0 = Time.get_ticks_msec()


func _js(code: String) -> Variant:
	return JavaScriptBridge.eval(code, true) if OS.has_feature("web") else null
