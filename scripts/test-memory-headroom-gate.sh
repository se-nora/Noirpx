#!/bin/sh
# Self-test for scripts/memory-headroom-gate.py: runs it against a fake probe and
# checks that it passes after a wait and at the threshold, refuses when memory
# stays short, fails on a probe that exits non-zero, hangs or prints anything but
# its three lines, rejects bad arguments, and that checks.sh runs it without
# options directly ahead of the hosted tests.
#
# usage: scripts/test-memory-headroom-gate.sh
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/memory-headroom-gate-selftest.XXXXXX")"
trap 'rm -rf "$work"' EXIT

fail() {
    echo "FAIL: $1" >&2
    for captured in "$work/out" "$work/err"; do
        [ ! -f "$captured" ] || sed 's/^/    /' "$captured" >&2
    done
    exit 1
}

# The fake probe. It records each call, then answers with $work/first on the
# first one and $work/later afterwards, $work/stderr on stderr and $work/status
# as its exit code. With $work/hang it records its own and a child's pid and
# waits for the child.
cat > "$work/probe" <<EOF
echo call >> "$work/calls"
if [ -f "$work/hang" ]; then
    sleep 300 &
    printf '%s\n%s\n' "\$\$" "\$!" > "$work/pids.tmp"
    mv "$work/pids.tmp" "$work/pids"
    wait
fi
[ ! -f "$work/stderr" ] || cat "$work/stderr" >&2
if [ "\$(wc -l < "$work/calls")" -eq 1 ]; then cat "$work/first"; else cat "$work/later"; fi
exit "\$(cat "$work/status")"
EOF

# figures <total bytes> <level> [swap used MB] [swap total MB]: the probe's lines.
figures() {
    printf 'hw.memsize: %s\n' "$1"
    printf 'kern.memorystatus_level: %s\n' "$2"
    printf 'vm.swapusage: total = %s.00M  used = %s.50M  free = 1.00M  (encrypted)\n' \
        "${4:-2048}" "${3:-1024}"
}

# gate <expected exit> [option...]: run the gate against the fake probe.
gate() {
    expected="$1"; shift
    rm -f "$work/calls"
    rc=0
    python3 "$here/memory-headroom-gate.py" --probe "sh '$work/probe'" "$@" \
        >"$work/out" 2>"$work/err" || rc=$?
    [ "$rc" -eq "$expected" ] || fail "$case_name: exit $rc, expected $expected"
}

calls() {
    if [ -f "$work/calls" ]; then
        wc -l < "$work/calls" | tr -d ' '
    else
        echo 0
    fi
}

# has <out|err> <text>
has() {
    grep -qF -- "$2" "$work/$1" || fail "$case_name: std$1 lacks '$2'"
}

echo 0 > "$work/status"

case_name=low-then-high
figures 17179869184 10 > "$work/first"
figures 17179869184 50 > "$work/later"
started="$(date +%s)"
gate 0 --probe-timeout 60 --bound 60 --interval 1
took=$(( $(date +%s) - started ))
[ "$(calls)" -eq 2 ] || fail "$case_name: $(calls) calls, expected 2"
[ "$took" -ge 1 ] || fail "$case_name: passed after ${took}s, expected a wait"
has out 'free 1638 MB (10%)'
has out 'memory headroom: waiting, '
has out 'free 8192 MB (50%)'
[ ! -s "$work/err" ] || fail "$case_name: stderr is not empty"
echo "ok: $case_name"

case_name=at-threshold
figures 4294967296 75 2047 2048 > "$work/first"
gate 0 --probe-timeout 60 --bound 60
[ "$(calls)" -eq 1 ] || fail "$case_name: $(calls) calls, expected 1"
has out 'total 4096 MB, free 3072 MB (75%), swap used 2047 MB of 2048 MB, needed 3072 MB'
! grep -qF 'waiting' "$work/out" || fail "$case_name: it waited"
echo "ok: $case_name"

case_name=low-throughout
figures 4294967296 74 0 0 > "$work/first"
cp "$work/first" "$work/later"
started="$(date +%s)"
gate 75 --probe-timeout 60 --bound 2 --interval 1
took=$(( $(date +%s) - started ))
[ "$took" -ge 2 ] || fail "$case_name: refused after ${took}s, expected the 2 s bound"
[ "$(calls)" -ge 1 ] || fail "$case_name: the probe never ran"
[ "$(cat "$work/err")" = "error: not enough free memory to start the hosted tests: free 3031 MB, need 3072 MB" ] ||
    fail "$case_name: wrong refusal"
echo "ok: $case_name"

case_name=failing
figures 17179869184 50 > "$work/first"
{ printf 'x%.0s' $(seq 300); echo boom; } > "$work/stderr"
echo 3 > "$work/status"
gate 70 --probe-timeout 60 --bound 60
[ "$(calls)" -eq 1 ] || fail "$case_name: $(calls) calls, expected 1"
has err 'exit code 3: '
has err 'boom'
[ ! -s "$work/out" ] || fail "$case_name: stdout is not empty"
rm "$work/stderr"
echo 0 > "$work/status"
echo "ok: $case_name"

case_name=hung
: > "$work/hang"
recorded=""
# A loaded machine may not get the fake probe to its pid file within the limit.
for limit in 1 5 20 60; do
    started="$(date +%s)"
    gate 70 --bound 60 --probe-timeout "$limit"
    took=$(( $(date +%s) - started ))
    [ "$took" -ge "$limit" ] || fail "$case_name: stopped after ${took}s, expected ${limit}s"
    has err "did not finish within $limit s"
    if [ -f "$work/pids" ]; then
        recorded=1
        break
    fi
done
[ -n "$recorded" ] || fail "the fake probe never recorded its processes"
waited=0
for pid in $(cat "$work/pids"); do
    while kill -0 "$pid" 2>/dev/null; do
        if [ "$waited" -ge 60 ]; then
            kill -9 $(cat "$work/pids") 2>/dev/null || true
            fail "$case_name: pid $pid is still running"
        fi
        sleep 1
        waited=$(( waited + 1 ))
    done
done
rm "$work/hang"
echo "ok: $case_name"

# garbage <name> <expected text>: the reply on stdin is a probe error.
garbage() {
    case_name="garbage: $1"
    cat > "$work/first"
    gate 70 --probe-timeout 60 --bound 60
    [ "$(calls)" -eq 1 ] || fail "$case_name: $(calls) calls, expected 1"
    [ ! -s "$work/out" ] || fail "$case_name: stdout is not empty"
    case "$(cat "$work/err")" in
      "error: memory probe failed: "*) ;;
      *) fail "$case_name: stderr does not start with the probe error" ;;
    esac
    has err "$2"
    echo "ok: $case_name"
}

garbage "empty output" "no hw.memsize line" < /dev/null
echo garbage > "$work/reply"
garbage "a stray word" "unexpected line 'garbage'" < "$work/reply"
for name in hw.memsize kern.memorystatus_level vm.swapusage; do
    figures 17179869184 46 | grep -v "^$name:" > "$work/reply"
    garbage "no $name" "no $name line" < "$work/reply"
done
echo "sysctl: unknown oid 'kern.memorystatus_level'" > "$work/stderr"
figures 17179869184 46 | grep -v '^kern\.' > "$work/reply"
garbage "unknown name" "no kern.memorystatus_level line; stderr: " < "$work/reply"
has err 'unknown oid'
rm "$work/stderr"
{ figures 17179869184 46; echo 'kern.memorystatus_level: 46'; } > "$work/reply"
garbage "level twice" "kern.memorystatus_level given twice: 'kern.memorystatus_level: 46'" < "$work/reply"
figures 17179869184 101 > "$work/reply"
garbage "level 101" "kern.memorystatus_level out of range: 'kern.memorystatus_level: 101'" < "$work/reply"
figures 17179869184 -1 > "$work/reply"
garbage "level -1" "unexpected line 'kern.memorystatus_level: -1'" < "$work/reply"
figures 0 46 > "$work/reply"
garbage "no memory" "hw.memsize out of range: 'hw.memsize: 0'" < "$work/reply"
figures "$(printf '1%.0s' $(seq 400))" 46 > "$work/reply"
garbage "400 digits" "unexpected line 'hw.memsize: 1" < "$work/reply"
figures 17179869184 46 | sed 's/^vm\.swapusage: .*/vm.swapusage: unknown/' > "$work/reply"
garbage "unknown swap" "unexpected line 'vm.swapusage: unknown'" < "$work/reply"
figures 17179869184 46 1024 "$(printf '1%.0s' $(seq 400))" > "$work/reply"
garbage "400-digit swap total" "unexpected line 'vm.swapusage: total = 1111" < "$work/reply"
{ figures 17179869184 46; echo 'extra: 1'; } > "$work/reply"
garbage "extra line" "unexpected line 'extra: 1'" < "$work/reply"
figures 17179869184 "$(printf '4\3776')" > "$work/reply"
garbage "invalid UTF-8" "unexpected line 'kern.memorystatus_level: 4\ufffd6'" < "$work/reply"

case_name=fails-while-waiting
figures 17179869184 10 > "$work/first"
echo garbage > "$work/later"
gate 70 --probe-timeout 60 --bound 60 --interval 1
[ "$(calls)" -eq 2 ] || fail "$case_name: $(calls) calls, expected 2"
has err "unexpected line 'garbage'"
echo "ok: $case_name"

case_name=usage
gate 2 --bound 0
gate 2 --interval x
[ "$(calls)" -eq 0 ] || fail "$case_name: the probe ran"
echo "ok: $case_name"

# check_wiring <checks.sh>: the gate runs in --full alone, with no options,
# between the last build and the hosted tests; its self-test is in --quick,
# --full and --scripts. A call of script_self_tests stands for its steps.
check_wiring() {
    python3 - "$1" <<'EOF'
import re
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    text = handle.read()


shared = re.search(r"^script_self_tests\(\) \{\n(.*?)^\}$", text, re.M | re.S)
if shared is None:
    sys.exit("no script_self_tests function")


def commands(mode):
    case = re.search(r"^  %s\)\n(.*?)^    ;;$" % mode, text, re.M | re.S)
    if case is None:
        sys.exit("no %s case" % mode)
    steps = re.sub(r"^ *script_self_tests\n", lambda _: shared[1], case[1], flags=re.M)
    code = "".join(line for line in steps.splitlines(True) if not line.lstrip().startswith("#"))
    return [" ".join(line.split()) for line in code.replace("\\\n", " ").splitlines() if line.strip()]


quick, full, scripts, ios = map(commands, ("--quick", "--full", "--scripts", "--ios"))
gate = 'run_step "memory headroom gate" python3 scripts/memory-headroom-gate.py'
self_test = 'run_step "memory-headroom-gate self-test" sh scripts/test-memory-headroom-gate.sh'
mentions = [index for index, line in enumerate(full) if "memory-headroom-gate.py" in line]
if len(mentions) != 1 or full[mentions[0]] != gate:
    sys.exit("--full does not run the gate exactly once, as: " + gate)
index = mentions[0]
if "--tsan-build" not in full[index - 1]:
    sys.exit("the gate does not directly follow the last build step")
if not any("hosted tests macOS Release build" in line for line in full[:index]):
    sys.exit("the gate does not follow the hosted build step")
if "test-without-building" not in full[index + 1]:
    sys.exit("the gate does not directly precede the hosted tests")
if any("memory-headroom-gate.py" in line for line in quick + scripts + ios):
    sys.exit("--quick, --scripts or --ios runs the gate")
if any(self_test not in steps for steps in (quick, full, scripts)):
    sys.exit("--quick, --full or --scripts lacks the self-test step")
EOF
}

case_name=wiring
rm -f "$work/out" "$work/err"
check_wiring "$here/checks.sh" 2>"$work/err" || fail "$case_name: scripts/checks.sh"
sed 's|python3 scripts/memory-headroom-gate\.py$|& --bound 1|' "$here/checks.sh" > "$work/appended.sh"
awk '/python3 scripts\/memory-headroom-gate\.py$/ { print $0 " \\"; print "        --bound 1"; next }
     { print }' "$here/checks.sh" > "$work/continued.sh"
for copy in appended continued; do
    ! cmp -s "$here/checks.sh" "$work/$copy.sh" || fail "$case_name: the $copy copy is unchanged"
    ! check_wiring "$work/$copy.sh" 2>"$work/err" || fail "$case_name: the $copy copy passed"
done
echo "ok: $case_name"

echo "all memory-headroom-gate self-tests passed"
