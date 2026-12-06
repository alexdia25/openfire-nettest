# Room codes through a real room server (netplay stage N6, alexdia25/openfire#154, wiki document 201). Starts this repo's Node server
# (server/src/node_server.mjs; needs Node and `npm ci` in server/), then three machines' NetSignals, each over a stand-in transport that
# makes and takes link codes as WebRtcTransport does (WebRTC itself needs a browser: the web pair in CI covers that):
#  - the host gets a room and a code; two joiners type it (one in lower case with a dash) and get peers 1 and 2;
#  - every machine links to every other: each pair has one offer and one answer, carried by the server (a full mesh);
#  - a wrong code, a code that is no room, and a full room are refused with the reason; the host leaving ends the room for the others.
# Run:
#   godot --headless --audio-driver Dummy --path . --script res://tests/signal_check.gd
extends SceneTree

const PORT := 18787

var _failures := 0
var _pid := -1


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_failures += 1


## A transport as NetSignal sees it: makes an offer or an answer as a link code, and notes what it took.
class Stand extends RefCounted:
	signal code_ready(peer: int, code: String)
	var me := -1
	var offered: Array = []    # peers it made offers to
	var answered: Array = []   # peers whose offers it answered
	var finished: Array = []   # peers whose answers it took

	func offer(peer: int) -> void:
		offered.append(peer)
		code_ready.emit(peer, WebRtcTransport.encode({"kind": "offer", "from": me, "to": peer, "sdp": "offer %d>%d" % [me, peer], "ice": []}))

	func accept(code: String) -> bool:
		var d := WebRtcTransport.decode(code)
		me = int(d["to"])
		answered.append(int(d["from"]))
		code_ready.emit(int(d["from"]), WebRtcTransport.encode({"kind": "answer", "from": me, "to": int(d["from"]), "sdp": "answer", "ice": []}))
		return true

	func finish(code: String) -> bool:
		finished.append(int(WebRtcTransport.decode(code)["from"]))
		return true


func _init() -> void:
	var node := "node.exe" if OS.get_name() == "Windows" else "node"
	var script := ProjectSettings.globalize_path("res://server/src/node_server.mjs")
	_pid = OS.create_process(node, [script, str(PORT)])
	_check(_pid > 0, "the room server starts (%s %s)" % [node, script])
	var base := "ws://127.0.0.1:%d" % PORT
	await _wait(1.0)

	var sig: Array = []
	var stands: Array = []
	var fails := ["", "", ""]
	var codes := ["", "", ""]
	for i in 3:
		var t := Stand.new()
		var s := NetSignal.new(t)
		var k := i
		s.failed.connect(func(why: String): fails[k] = why)
		s.room_ready.connect(func(c: String, _p: int): codes[k] = c)
		stands.append(t)
		sig.append(s)

	sig[0].create(base)
	await _until(func(): return codes[0] != "" or fails[0] != "", sig)
	_check(sig[0].me == 0 and NetSignal.clean_code(codes[0]) == codes[0], "the host has a room: code %s, peer 0" % codes[0])

	sig[1].join(base, codes[0])
	await _until(func(): return stands[0].finished.size() == 1, sig)
	var typed: String = codes[0].substr(0, 2).to_lower() + "-" + codes[0].substr(2).to_lower()
	_check(sig[2].join(base, typed), "a code typed in lower case with a dash is a code")
	await _until(func(): return stands[0].finished.size() == 2 and stands[1].finished.size() == 1, sig)
	_check(sig[1].me == 1 and sig[2].me == 2 and stands[1].me == 1 and stands[2].me == 2, "the joiners are peers 1 and 2, and their transports know it")
	_check(stands[0].offered == [1, 2] and stands[0].finished == [1, 2], "the host offered to each joiner and took both answers")
	_check(stands[1].answered == [0] and stands[1].offered == [2] and stands[1].finished == [2], "the first joiner answered the host and offered to the second")
	_check(stands[2].answered.size() == 2 and stands[2].answered.has(0) and stands[2].answered.has(1) and stands[2].offered.is_empty(),
		"the second joiner answered both: every machine is linked to every other")
	_check(fails == ["", "", ""], "no failures %s" % str(fails))

	# refusals
	var bad := NetSignal.new(Stand.new())
	_check(not bad.join(base, "AB1") and bad.error == "bad_code", "a code that cannot be one is refused before any connection")
	var other := "AAAAA" if codes[0] != "AAAAA" else "BBBBB"
	var why := [""]
	bad.failed.connect(func(w: String): why[0] = w)
	bad.join(base, other)
	await _until(func(): return why[0] != "", [bad])
	_check(why[0] == "no_room", "a code that is no room: no_room (%s)" % why[0])
	var third := NetSignal.new(Stand.new())
	var fourth := NetSignal.new(Stand.new())
	var why4 := [""]
	fourth.failed.connect(func(w: String): why4[0] = w)
	third.join(base, codes[0])
	await _until(func(): return third.me == 3, sig + [third])
	fourth.join(base, codes[0])
	await _until(func(): return why4[0] != "", sig + [third, fourth])
	_check(why4[0] == "full", "a fifth machine: full (%s)" % why4[0])
	third.close()
	await _wait(0.3)

	# the host leaves
	sig[0].close()
	await _until(func(): return fails[1] != "" and fails[2] != "", sig)
	_check(fails[1] == "closed" and fails[2] == "closed" and not sig[1].is_in_room(), "the host leaves: the room is over for the others (%s)" % str(fails))
	var unreachable := NetSignal.new(Stand.new())
	var why5 := [""]
	unreachable.failed.connect(func(w: String): why5[0] = w)
	unreachable.create("ws://127.0.0.1:1")
	await _until(func(): return why5[0] != "", [unreachable], 15000)
	_check(why5[0] == "unreachable", "no server there: unreachable (%s)" % why5[0])

	if _pid > 0:
		OS.kill(_pid)
	print("signal_check: %s" % ("PASS" if _failures == 0 else "%d FAILED" % _failures))
	quit(_failures)


## Polls the machines until `done` says so, at most `limit_ms`.
func _until(done: Callable, machines: Array, limit_ms := 5000) -> void:
	var t0 := Time.get_ticks_msec()
	while not done.call() and Time.get_ticks_msec() - t0 < limit_ms:
		for s in machines:
			s.poll()
		await process_frame


func _wait(seconds: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < seconds * 1000:
		await process_frame
