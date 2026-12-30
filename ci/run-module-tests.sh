#!/bin/bash
# Runs every live-module test suite (live-modules/tests/zz_*.gd) headless in
# Godot 4.7.2 and fails if any suite fails or does not report a result.
#
# Each zz_ test is run with a particular set of modules. The module set comes
# from one of two places, in this order:
#   1. the file's own `tests/run.sh ... zz_NAME` invocation in a comment, or
#   2. its row in live-modules/tests/README.md's "| Test | Run with |" table
#      (some tests, e.g. zz_ui_hookups, declare the set only there).
# The chosen invocation runs through live-modules/tests/run.sh (which imports
# the project once, then boots the game headless so the suite prints
# `PASS`/`FAIL` lines and a final `RESULT N passed, M failed` line).
# A test with no invocation in either place is a failure: say how to run it.
#
# Usage:  GODOT=/path/to/Godot_v4.7.2-stable_linux.x86_64 ci/run-module-tests.sh
# A single suite name limits the run:  ci/run-module-tests.sh zz_soular
set -u
REPO=$(cd "$(dirname "$0")/.." && pwd)
: "${GODOT:?set GODOT to the Godot 4.7.2 binary}"
RUN="$REPO/live-modules/tests/run.sh"
TESTS="$REPO/live-modules/tests"
README="$TESTS/README.md"

# The module list for a test, from its README "| `zz_NAME.gd` | `<cmd>` |" row
# (the first backtick-quoted command in the second cell). Empty if no row.
readme_cmd() {
	grep -E "^\| \`$1\.gd\` \| \`" "$README" 2>/dev/null | head -1 \
		| sed -E 's/^\| `[^`]*\.gd` \| `([^`]*)`.*/\1/'
}

only=${1:-}
# Space-separated suite names to run but not fail the build on (a known-flaky
# test awaiting a fix). Keep this empty; name a suite here only with a comment
# pointing at the issue, and take it off once the flake is fixed.
SKIP_BLOCKING=${SKIP_BLOCKING:-}
pass=0
fail=0
failed=()
flaky=()

for f in "$TESTS"/zz_*.gd; do
	name=$(basename "$f" .gd)
	[ -n "$only" ] && [ "$name" != "$only" ] && continue
	# The run.sh invocation: from the file (handles the two tests whose command
	# sits on the line after `Run:`, and `net=net_stub`), else the README row.
	inv=$(grep -oE "tests/run\.sh [a-zA-Z0-9_= ]*${name}( |\$)" "$f" | head -1)
	if [ -n "$inv" ]; then
		args=${inv#tests/run.sh }
	else
		args=$(readme_cmd "$name")
	fi
	if [ -z "$args" ]; then
		echo "FAIL $name  (no 'tests/run.sh ... $name' line in the file and no README row — add one)"
		fail=$((fail + 1)); failed+=("$name"); continue
	fi
	out=$(GODOT="$GODOT" bash "$RUN" $args 2>&1)
	code=$?
	result=$(printf '%s\n' "$out" | grep -E "^RESULT " | tail -1)
	if [ $code -ne 0 ] || [ -z "$result" ] || ! printf '%s' "$result" | grep -qE ", 0 failed$"; then
		if printf ' %s ' "$SKIP_BLOCKING" | grep -q " $name "; then
			echo "FLAKY $name  (exit $code; ${result:-no RESULT line}) — not blocking, see SKIP_BLOCKING"
			printf '%s\n' "$out" | grep -E "^FAIL " | head -8 | sed 's/^/    /'
			flaky+=("$name")
		else
			echo "FAIL $name  (exit $code; ${result:-no RESULT line})"
			printf '%s\n' "$out" | grep -iE "^FAIL |error|no module" | head -8 | sed 's/^/    /'
			fail=$((fail + 1)); failed+=("$name")
		fi
	else
		echo "ok   $name  ($result)"
		pass=$((pass + 1))
	fi
done

echo "--------------------------------------------------"
echo "suites: $((pass + fail + ${#flaky[@]}))   passed: $pass   failed: $fail   non-blocking: ${#flaky[@]}"
[ ${#flaky[@]} -ne 0 ] && echo "non-blocking (flaky) suites: ${flaky[*]}"
if [ $fail -ne 0 ]; then
	echo "failed suites: ${failed[*]}"
	exit 1
fi
if [ $pass -eq 0 ]; then
	echo "no suites ran"
	exit 1
fi
