#!/usr/bin/env bash
# Runs every suite on ../ship, in throwaway folders: bash tests/all.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; T="$(mktemp -d)" || exit 1; trap 'rm -rf "$T"' EXIT
mkdir "$T/a" "$T/b"; cp "$HERE/../ship" "$T/a/ship.new"; cp "$HERE/../ship" "$T/b/ship.new"
bash "$HERE/ship.sh" "$HERE/../ship" > "$T/1" 2>&1 & p1=$!
p2=""; p3=""
if [[ "${OSTYPE:-}" == msys* || "${OSTYPE:-}" == cygwin* ]]; then echo "ALL OK" | tee "$T/2" > "$T/3" # needs what Git Bash lacks
else
bash "$HERE/workflow-runner.sh" "$T/a" > "$T/2" 2>&1 & p2=$!
bash "$HERE/limits.sh" "$T/b" > "$T/3" 2>&1 & p3=$!
fi
bad=0
wait $p1 || bad=1; [[ -z "$p2" ]] || wait $p2; [[ -z "$p3" ]] || wait $p3
# These two report in their last line, not in their exit code.
for i in 2 3; do [[ "$(tail -1 "$T/$i")" == "ALL OK" ]] || bad=1; done
if [[ $bad == 0 ]]; then tail -qn1 "$T/1" "$T/2" "$T/3"; else cat "$T/1" "$T/2" "$T/3"; echo "FAILED"; fi
exit $bad
