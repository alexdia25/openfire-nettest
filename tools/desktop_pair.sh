#!/usr/bin/env bash
# Two desktop programs play the recorded match (netplay stage N8, alexdia25/openfire#156, wiki document 205), each typing two players'
# recorded words (tests/recorded_match/net_pair.gd). Both programs' confirmed hashes must be the recording's first ticks.
#
#   GODOT=<Godot 4.7 binary> tools/desktop_pair.sh <recorded.txt> <out dir> server=ws://127.0.0.1:8787 [cut=200]    by room code
#   GODOT=<Godot 4.7 binary> tools/desktop_pair.sh <recorded.txt> <out dir> address=127.0.0.1:38301 [cut=200]       by IP address
#
# recorded.txt: the recording's per-tick hashes (tests/match_check.gd -- --record <log> <recorded.txt>). By room code it needs the WebRTC
# extension (tools/fetch_webrtc.sh) and a room server (node server/src/node_server.mjs 8787).
set -u
cd "$(dirname "$0")/.."
GODOT=${GODOT:-godot}
ref=$1; out=$2; shift 2
mkdir -p "$out"
rm -f "$out"/{host,join}.{txt,log}
run() { timeout 120 "$GODOT" --headless --audio-driver Dummy --path . res://tests/recorded_match/match_web.tscn -- "net=$1" "out=$out/$1.txt" "${@:2}" > "$out/$1.log" 2>&1; }
run host "$@" & h=$!
code=
case " $* " in
	*" server="*)   # the host's program prints its room's code
		for i in $(seq 60); do
			code=$(sed -n 's/^net_pair host: in room \([A-Z0-9]*\) .*/\1/p' "$out/host.log" 2>/dev/null)
			[ -n "$code" ] && break
			sleep 0.5
		done
		echo "the host's room code: ${code:-none}" ;;
	*) sleep 1 ;;
esac
run join "$@" "code=$code" & j=$!
fail=0
wait $h || { echo "FAIL  the host program: $out/host.log"; fail=1; }
wait $j || { echo "FAIL  the joining program: $out/join.log"; fail=1; }
for r in host join; do
	grep -a "link timed\|confirmed in\|linked again\|closing" "$out/$r.log"
	n=$(grep -c . "$out/$r.txt" 2>/dev/null || true)
	if [ "${n:-0}" -gt 0 ] && cmp -s <(grep . "$ref" | head -n "$n") <(grep . "$out/$r.txt"); then
		echo "ok    $r: all $n confirmed ticks agree with the recording"
	else
		echo "FAIL  $r: its ${n:-0} ticks differ from the recording's"
		fail=1
	fi
done
exit $fail
