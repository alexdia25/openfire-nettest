extends Node
## One of two browser pages that play the recorded match over a real WebRTC link (alexdia25/openfire#151, netplay stage N3, wiki document
## 198). The "Replay" export's page runs this instead of the replay when its address says `?net=host` or `?net=join` (match_web.gd); the
## engine's tools/ci/web_pair.mjs opens both and swaps their link codes (window.ofLinkCode -> the other page's window.ofRemoteCode).
## Since netplay stage N4 (#152, wiki document 199) the two pages go through the whole handshake, as Link play does: hello (the same build
## and gameplay data), the host times the link, sends the start (its MatchSetup, with the netplay settings), both set the match up and say
## ready (its SimHash), and the host's "go" starts both at the same moment: each page says when (window.ofNetStart, Date.now()).
## Since N5 (#153, wiki document 200) they meet in the room first (NetRoom): the joiner's person arrives as a row, the host places its own,
## the joiner says Ready, and the host starts from the room; each page hands its room's setup over (window.ofRoomState), which must agree.
## Then each page plays the match under a NetSession: the host types players 1 and 2's recorded words, the joiner players 3 and 4's, tick by
## tick; every confirmed tick is hashed. After TICKS confirmed ticks the page hands the hashes over (window.ofNetHashes), which must equal
## the recording's and the other page's. `window.ofError` says what went wrong.
## Since N6 (#154, wiki document 201), with `&server=<room server>` in the address the pages meet by ROOM CODE instead: the host's page asks
## the server for a room and hands its code over (window.ofLinkCode), the joiner's page joins with it (window.ofRemoteCode), and the server
## carries the link codes. Everything after the link is the same.
## Since N7 (#155, wiki document 203) a NetWatch runs beside the session. With `&cut=<tick>` the joiner's page closes its link at that tick: the
## match must pause, the pages link again through the room server, and every tick still be the recording's (window.ofNetRelinks counts).

const RM := preload("recorded_match.gd")
const SR := preload("session_replay.gd")
const LOG := "res://tests/recorded_match/match_log.json"
const TICKS := 600            # ten seconds of play
const OWNERS := [0, 0, 1, 1]  # the host types players 1 and 2, the joiner 3 and 4

var role := "host"
var transport := WebRtcTransport.new()
var handshake: NetHandshake
var room: NetRoom
var _readied := false
var session: NetSession
var watch: NetWatch
var _setup: MatchSetup
var _relinks := 0
var _cut_at := int(str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('cut') || '0'", true)))
var _mc: MatchController
var _pack: Pack
var _ilog: InputLog
var _words: Array = []
var _answered := false
var _start_sent := false
var _started := false
var _done := false
var _t0 := 0
## "" = link codes; else meet by room code through this server. Only the page's own `server=` counts, not the project setting (the live
## server): the run must test the way of meeting its address asks for, and CI must not lean on the live server.
var _room_server := String(JavaScriptBridge.eval("new URLSearchParams(location.search).get('server') || ''", true)).strip_edges()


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
		if _room_server == "":
			_js("window.ofLinkCode = %s;" % JSON.stringify(code)))
	if _room_server != "":
		transport.signalling = NetSignal.new(transport)
		transport.signalling.room_ready.connect(func(code: String, peer: int):
			print("net_pair %s: in room %s as peer %d" % [role, code, peer])
			if role == "host":
				_js("window.ofLinkCode = %s;" % JSON.stringify(code)))
		transport.signalling.failed.connect(func(why: String):
			_js("window.ofError = %s;" % JSON.stringify("the room server: " + why)))
	transport.peer_connected.connect(func(peer: int):
		print("net_pair %s: linked to peer %d" % [role, peer])
		if handshake != null:   # again, during the match
			_relinks += 1
			_js("window.ofNetRelinks = %d;" % _relinks)
			return
		handshake = NetHandshake.new(transport, transport.me, NetIdentity.of(_pack))
		handshake.hello_agreed.connect(func(p: int): print("net_pair %s: peer %d runs the same build and gameplay data" % [role, p]))
		handshake.refused.connect(func(_p: int, why: String, detail: String):
			_js("window.ofError = %s;" % JSON.stringify("refused (%s): %s" % [why, detail])))
		handshake.setup_received.connect(func(setup: MatchSetup): _set_up(setup))
		handshake.hello_agreed.connect(func(_p: int):
			if room == null:   # on to the room, as Link play goes on to the side-pick screen
				room = NetRoom.new(handshake, _pack, RM.match_setup(_pack) if role == "host" else null)
				if role == "host":
					room.setup.net_settings["hash_every"] = 1
					room.move_own(0, -1)   # the host's person into the first column (the computers already fill every side)
				print("net_pair %s: in the room" % role)))
	if role == "host":
		if _room_server != "":
			transport.signalling.create(_room_server)
		else:
			transport.offer(1)
	print("net_pair %s: waiting for the link%s" % [role, (" (room server %s)" % _room_server) if _room_server != "" else ""])


func _process(_delta: float) -> void:
	if handshake == null:
		transport.poll()
		if not _answered:
			var code := str(_js("window.ofRemoteCode || ''"))
			if code != "" and _room_server != "":
				_answered = true
				if role == "join" and not transport.signalling.join(_room_server, code):
					_js("window.ofError = %s;" % JSON.stringify("not a room code: " + code))
			elif code != "":
				_answered = true
				var ok := transport.accept(code) if role == "join" else transport.finish(code)
				if not ok:
					_js("window.ofError = %s;" % JSON.stringify("the other page's code was refused: " + transport.error))
		return
	if not _started:
		if room != null:
			room.poll()
		else:
			handshake.poll()
		if room != null and role == "join" and not _readied and room.my_people() > 0:
			_readied = true
			room.set_ready(true)
			print("net_pair join: my row is in the room, ready")
		if room != null and role == "host" and not _start_sent and room.problem() == "":
			_start_sent = true
			print("net_pair host: link timed (round trip %d ms), everyone ready, starting" % handshake.rtt.get(1, -1))
			var setup := room.start()
			_set_up(setup)
		if session != null and handshake.go_due():
			_started = true
			session.start()
			watch = NetWatch.new(session, handshake, _setup)
			watch.over.connect(func(why: String): _js("window.ofError = %s;" % JSON.stringify("the match stopped: " + why)))
			_mc.set_process(true)   # from here the match's own _process hands the session each frame
			_t0 = Time.get_ticks_msec()
			_js("window.ofNetStart = Date.now();")
			print("net_pair %s: started" % role)
		return
	watch.frame(_delta)
	if _cut_at > 0 and role == "join" and session.confirmed >= _cut_at:
		_cut_at = 0
		print("net_pair join: closing the link at tick %d" % session.confirmed)
		transport.drop_link(0)
	if not _done and session.confirmed >= TICKS:
		_done = true
		var out := PackedStringArray()
		for t in range(1, TICKS + 1):
			out.append(String(session.hashes.get(t, "missing")))
		print("net_pair %s: %d ticks confirmed in %d ms; %d restores (%d wrong guesses), %d guessed, %d stalled, %d desyncs" % [role, TICKS,
			Time.get_ticks_msec() - _t0, session.restores, session.mispredictions, session.guessed_ticks, session.stalled_ticks, session.desyncs.size()])
		_js("window.ofNetHashes = %s;" % JSON.stringify("\n".join(out)))


## The match, set up and held at tick 0 until the host's "go"; its hash tells the host it is ready. The match is the recording's whatever
## the room set up (its people play the recorded words); the room's setup is handed to the page to compare.
func _set_up(setup: MatchSetup) -> void:
	if session != null:
		return
	_js("window.ofRoomState = %s;" % JSON.stringify(JSON.stringify(setup.to_dict())))
	var m := RM.new_match(_pack, self, _ilog, TICKS)
	_mc = m[0]
	_mc.set_process(false)
	var me := 0 if role == "host" else 1
	session = NetSession.new(_mc, transport, me, 2, OWNERS, [false, false, false, false])
	setup.apply_net(session)
	_setup = setup
	for p in OWNERS.size():
		if OWNERS[p] == me:
			var w: Dictionary = _words[p]
			session.local_input[p] = func(t: int) -> int: return int(w.get(t, 0))
	handshake.mark_ready(SimHash.of_match(_mc)["hash"])
	print("net_pair %s: set up, ready" % role)


func _js(code: String) -> Variant:
	return JavaScriptBridge.eval(code, true) if OS.has_feature("web") else null
