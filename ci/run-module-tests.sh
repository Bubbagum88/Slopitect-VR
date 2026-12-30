#!/bin/bash
# Runs every live-module test suite (live-modules/tests/zz_*.gd) headless in
# Godot 4.7.2 and fails if any suite fails or does not report a result.
#
# Each zz_ test carries its own invocation in a comment, e.g.
#   # ... Run: tests/run.sh lib controls vrui save projects audio soular zz_soular
# This driver pulls that `tests/run.sh ... zz_NAME` out of each file and runs
# it through live-modules/tests/run.sh (which imports the project once, then
# boots the game headless so the suite prints `PASS`/`FAIL` lines and a final
# `RESULT N passed, M failed` line).
#
# Usage:  GODOT=/path/to/Godot_v4.7.2-stable_linux.x86_64 ci/run-module-tests.sh
# A single suite name limits the run:  ci/run-module-tests.sh zz_soular
set -u
REPO=$(cd "$(dirname "$0")/.." && pwd)
: "${GODOT:?set GODOT to the Godot 4.7.2 binary}"
RUN="$REPO/live-modules/tests/run.sh"
TESTS="$REPO/live-modules/tests"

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
	# The run.sh invocation, taken straight from the file (handles the two
	# tests whose command sits on the line after `Run:`, and `net=net_stub`).
	inv=$(grep -oE "tests/run\.sh [a-zA-Z0-9_= ]*${name}( |\$)" "$f" | head -1)
	if [ -z "$inv" ]; then
		echo "FAIL $name  (no 'tests/run.sh ... $name' invocation found in the file)"
		fail=$((fail + 1)); failed+=("$name"); continue
	fi
	args=${inv#tests/run.sh }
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
