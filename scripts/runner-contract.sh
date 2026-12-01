#!/usr/bin/env bash
#
# Contract test between jPipe's Python export and jpipe-runner (#165).
#
# For each fixture below, export the justification (-f JSON) and its step
# library (-f PYTHON) with the given fat JAR, then dry-run the library on the
# justification with the installed jpipe-runner. A freshly generated library
# must import, bind every step, and be refused only for what a skeleton cannot
# know: evidence that observes nothing (V07E) and produces nothing (V10E).
# Any other diagnostic means the generated code and the runner's API drifted
# apart. The same holds once the commented-out conclusion and sub-conclusions
# are uncommented, as the generated note invites; then every element must also
# be bound to a step, since jpipe-runner 4.6 drops a step whose id names no
# element without a diagnostic.
#
# Needs jpipe-runner 4.6 or later: earlier releases report the same two
# problems as JP018 and JP012.
# Usage: scripts/runner-contract.sh <jpipe-cli fat JAR>
#   JPIPE_RUNNER  the runner command (default: jpipe-runner on PATH)
#   PYTHON        a Python interpreter to read the JSON report (default: python3)

set -euo pipefail

JAR=${1:?usage: $0 <jpipe-cli fat JAR>}
RUNNER=${JPIPE_RUNNER:-jpipe-runner}
PYTHON=${PYTHON:-python3}
ROOT=$(cd "$(dirname "$0")/.." && pwd)

# <example file>:<justification> -- one per shape the exporter handles: a plain
# model, a template implementation, a merge bound by several ids, a refine whose
# hook becomes a sub-conclusion, and elements sharing a label, whose functions
# must keep distinct names for the runner to see both steps.
FIXTURES=(
  "000_minimal.jd:minimal"
  "005_override.jd:indirect"
  "011_unifying_while_compising.jd:assembled_2"
  "012_chaining_operators.jd:with_refine_1"
  "009_refine.jd:expected"
  "010_assemble.jd:expected_3"
)

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

version=$("$RUNNER" --version 2>/dev/null | tail -n 1)
echo "$version"
if ! [[ $version =~ ^jpipe-runner\ ([0-9]+)\.([0-9]+) ]] ||
  (( BASH_REMATCH[1] < 4 || (BASH_REMATCH[1] == 4 && BASH_REMATCH[2] < 6) )); then
  echo "error: the runner contract needs jpipe-runner 4.6 or later, found '$version'" >&2
  exit 2
fi

# Reads a JSON dry-run report on stdin; fails unless the verdict is invalid
# and every diagnostic is a V07E or V10E error, both codes appearing. With
# "all-bound" as second argument, also fails unless every element is bound.
check_report() {
  "$PYTHON" -I -c '
import json, sys
label = sys.argv[1]
report = json.load(sys.stdin)
if sys.argv[2:] == ["all-bound"]:
    unbound = [e["id"] for e in report["elements"] if e["bound_to"] is None]
    if unbound:
        sys.exit(f"{label}: no step bound to {unbound}")
found = [(d["code"], d["severity"]) for d in report["diagnostics"]]
codes = {code for code, _ in found}
verdict = report["verdict"]
unexpected = [d for d in found if d[0] not in ("V07E", "V10E") or d[1] != "error"]
if unexpected or codes != {"V07E", "V10E"} or verdict != "invalid":
    sys.exit(f"{label}: expected only V07E and V10E errors, got {found} (verdict {verdict})")
print(f"{label}: ok ({len(found)} diagnostics, all V07E/V10E)")
' "$@"
}

# Runs a dry run, keeping the JSON report; the runner exits non-zero on an
# invalid verdict, which is the expected outcome here.
dry_run() {
  "$RUNNER" --library "$1" --dry-run --json "$2" > "$3" || true
}

failed=0
for fixture in "${FIXTURES[@]}"; do
  file=${fixture%%:*}
  model=${fixture##*:}
  json="$WORK/$model.json"
  steps="$WORK/${model}_steps.py"
  live="$WORK/${model}_live_steps.py"

  java -jar "$JAR" process -i "$ROOT/examples/$file" -m "$model" -f JSON -o "$json" > /dev/null
  java -jar "$JAR" process -i "$ROOT/examples/$file" -m "$model" -f PYTHON -o "$steps" > /dev/null

  dry_run "$steps" "$json" "$WORK/$model.report.json"
  check_report "$model" < "$WORK/$model.report.json" || failed=1

  # Uncomment every commented-out step, leaving the note above it a comment.
  sed -E 's/^# (@|def |    )/\1/' "$steps" > "$live"
  dry_run "$live" "$json" "$WORK/$model.live.report.json"
  check_report "$model (uncommented)" all-bound < "$WORK/$model.live.report.json" || failed=1
done

exit "$failed"
