#!/bin/sh
# legacy-input-check.sh — Ratchet against new use of the legacy input path.
#
# GameplayInput, GameplayInputResult, GameplayControls, GameplayControl,
# HeldInput and ShimInputAdapter are legacy until `remove-legacy-gameplay-input`
# deletes them: they are still the live input path, so they cannot be deleted
# or marked @available(deprecated) (every Swift warning is an error). New input
# code uses the InputAdapters types instead. This check turns "no new use" into
# a failure.
#
# Rules:
#   - For every *.swift file under Sources/, AppleHost/, Tests/ and
#     AppleHostTests/, count the LINES that name one of the six types as a whole
#     word (case-sensitive: heldInput, releaseHeldInput, gameplayControls,
#     MyGameplayInput and HeldInputs do not match). Comments naming a legacy
#     type count too.
#   - Compare with the committed baseline Tests/LegacyInputBaseline.txt, one
#     `path<TAB>count` line per file, count >= 1, no blank or comment lines.
#   - A file without an entry, or with more lines than its entry, fails (exit 1).
#   - A lower count or a vanished file passes with a NOTE that the baseline can
#     be lowered.
#   - A missing or malformed baseline, an unusable ROOT or a grep failure fails
#     closed (exit 2).
#
# usage: sh scripts/legacy-input-check.sh [--print] [ROOT [BASELINE]]
#   ROOT      repository root, default `.`
#   BASELINE  default ROOT/Tests/LegacyInputBaseline.txt; a relative path is
#             taken from the caller's directory
#   --print   print the current counts as baseline content and exit 0; with
#             this the baseline is regenerated, never hand-edited or hand-merged
#
# Exit 0 pass, 1 new or raised use, 2 usage or baseline error.
set -eu

usage() {
    echo "usage: sh scripts/legacy-input-check.sh [--print] [ROOT [BASELINE]]" >&2
    exit 2
}

print_only=0
if [ "$#" -gt 0 ]; then
    case "$1" in
        --print) print_only=1; shift ;;
        --*) usage ;;
    esac
fi
if [ "$#" -gt 2 ]; then
    usage
fi

ROOT="${1:-.}"
BASELINE="${2:-}"
case "$BASELINE" in
    "" | /*) ;;
    *) BASELINE="$PWD/$BASELINE" ;;
esac

LC_ALL=C
export LC_ALL

if ! cd "$ROOT" 2>/dev/null; then
    echo "ERROR: root not found: $ROOT"
    exit 2
fi
if [ -z "$BASELINE" ]; then
    BASELINE="$PWD/Tests/LegacyInputBaseline.txt"
fi

dirs=""
for d in Sources AppleHost Tests AppleHostTests; do
    if [ -d "$d" ]; then
        dirs="$dirs $d"
    fi
done
if [ -z "$dirs" ]; then
    echo "ERROR: no Sources/AppleHost/Tests/AppleHostTests under $ROOT"
    exit 2
fi

raw=""
current=""
report=""
trap 'rm -f "$raw" "$current" "$report"' EXIT
trap 'exit 1' INT TERM
raw="$(mktemp "${TMPDIR:-/tmp}/legacy-input.XXXXXX")"
current="$(mktemp "${TMPDIR:-/tmp}/legacy-input.XXXXXX")"
report="$(mktemp "${TMPDIR:-/tmp}/legacy-input.XXXXXX")"

PATTERN='(^|[^A-Za-z0-9_])(GameplayInput|GameplayInputResult|GameplayControls|GameplayControl|HeldInput|ShimInputAdapter)([^A-Za-z0-9_]|$)'

# $dirs is split on purpose: it is a list of fixed directory names.
rc=0
grep -r -c -E --include='*.swift' -e "$PATTERN" -- $dirs > "$raw" || rc=$?
if [ "$rc" -gt 1 ]; then
    echo "ERROR: grep failed ($rc)"
    exit 2
fi

awk '{ if (match($0, /:[0-9]+$/)) { n = substr($0, RSTART + 1) + 0; if (n > 0) printf "%s\t%d\n", substr($0, 1, RSTART - 1), n } }' "$raw" | sort > "$current"

if [ "$print_only" -eq 1 ]; then
    cat "$current"
    exit 0
fi

if [ ! -f "$BASELINE" ]; then
    echo "ERROR: baseline $BASELINE missing (create it from --print)"
    exit 2
fi

rc=0
awk -F'\t' '
FILENAME == ARGV[1] {
    if (NF != 2 || $2 !~ /^[1-9][0-9]*$/ || ($1 in base)) {
        printf "ERROR: %s:%d: expected path<TAB>count>=1, no blank lines or duplicate paths\n", ARGV[1], FNR
        bad = 1
        next
    }
    base[$1] = $2 + 0
    order[++count] = $1
    next
}
{
    seen[$1] = 1
    n = $2 + 0
    if (!($1 in base)) {
        printf "FAIL: %s has %d legacy input line(s) and no entry in %s\n", $1, n, ARGV[1]
        fail = 1
    } else if (n > base[$1]) {
        printf "FAIL: %s has %d legacy input line(s), baseline allows %d\n", $1, n, base[$1]
        fail = 1
    } else if (n < base[$1]) {
        printf "NOTE: %s has %d legacy input line(s), baseline %d: baseline can be lowered\n", $1, n, base[$1]
    }
}
END {
    for (i = 1; i <= count; i++) {
        if (!(order[i] in seen)) {
            printf "NOTE: %s has no legacy input line (or is gone): baseline can be lowered\n", order[i]
        }
    }
    exit (bad ? 2 : (fail ? 1 : 0))
}
' "$BASELINE" "$current" > "$report" || rc=$?
cat "$report"

if [ "$rc" -eq 0 ]; then
    echo "=== legacy-input: PASS ==="
else
    echo "=== legacy-input: FAIL ==="
    if [ "$rc" -eq 1 ]; then
        echo "Fix: remove the new use. A moved or renamed file: re-run \`--print\` (see README). Raising an entry is an owner decision."
    fi
fi
if grep -q '^NOTE:' "$report"; then
    echo "Lower: sh scripts/legacy-input-check.sh --print > Tests/LegacyInputBaseline.txt"
fi
exit "$rc"
