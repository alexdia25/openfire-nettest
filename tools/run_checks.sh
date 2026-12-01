#!/usr/bin/env bash
# Runs the game's own headless checks (tests/*.gd), each its own Godot run, with a timeout so a broken check cannot hang
# the run. The engine's own checks run from its checkout: addons/openfire_engine/tools/run_tests.sh.
#
#   GODOT=<Godot 4.7 binary> tools/run_checks.sh [name filter]
#
# Exit status: the number of failing checks. Each check's output is in .godot/checks/<name>.log.
set -u
cd "$(dirname "$0")/.."
GODOT=${GODOT:-godot}
mkdir -p .godot/checks
"$GODOT" --headless --audio-driver Dummy --path . --import > .godot/checks/_import.log 2>&1
failed=0
for f in tests/*.gd; do
	name=$(basename "$f" .gd)
	if [ $# -gt 0 ] && [[ "$name" != *"$1"* ]]; then
		continue
	fi
	if timeout 600 "$GODOT" --headless --audio-driver Dummy --path . --script "res://$f" > ".godot/checks/$name.log" 2>&1; then
		echo "pass  $name"
	else
		echo "FAIL  $name (.godot/checks/$name.log)"
		failed=$((failed + 1))
	fi
done
exit $failed
