#!/bin/sh
# scripts/measure-fire-oil-watchdog.sh
# Measures HeadlessWatchdogTests.testTenThousandTicksFireOverOilCompletes at
# the 0.75.1 baseline commit and at main (and, when main is slower, at the
# first-parent merges between them), using the test's own printed thread CPU
# time ("FireOverOil: <ms> ms") as the only decision metric.
#
# Source trees come from `git archive`; HEAD is never moved. Every artifact the
# script writes lives under MEASURE_DIR (default <repo>/.build/measure); swift
# itself also writes its usual user-level caches. Run `help` for usage.

set -eu

SLOW_ENV_AT_START="${NOIRPX_SLOW_TESTS-<unset>}"
unset NOIRPX_SLOW_TESTS

BASE_SHA=f70c3a9999409ecf89e530ec158dc5af31dd6bf4
BASE_VERSION=0.75.1
TEST_FILE=Tests/SimulationCoreTests/HeadlessWatchdogTests.swift
TEST_FILTER='HeadlessWatchdogTests/testTenThousandTicksFireOverOilCompletes'
TEST_NAME=testTenThousandTicksFireOverOilCompletes
PROBE_FILTER='SaveCodecTests/testTickZeroRoundTripKeepsCommandsAndAdvancesIdentically'
PROBE_MARKER='Control snapshot chunks:'
BUDGET_MS=45000
RUN_CAP=40
MIN_FREE_KB=10485760
BISECT_MAX_STEPS=11
BISECT_MAX_REPEATS=4

usage() {
    cat <<'EOF'
usage: sh scripts/measure-fire-oil-watchdog.sh <command> [args]

Commands (run in this order; each is resumable from the state files):
  help                 this text (writes nothing, runs no git or swift)
  plan                 dry run: SHAs, checks, candidates, segments, command
                       lines, schedule and budget (read-only git, no swift)
  init                 create MEASURE_DIR, record session.env (MAIN_SHA once),
                       environment.txt, candidates.tsv
  prepare <base|main|full-sha>
                       extract the tree with git archive and build it
                       (release, tests included); idempotent
  probe                decide whether --parallel output shows test prints
  unloaded             isolated runs B M B M B M (+ up to 2 extension pairs)
  loaded               isolated runs B M B M under hw.ncpu `yes` busy loops
  parallel             full --parallel suite once at BASE and once at MAIN
  verdict              classify from unloaded runs; write verdict.txt
  bisect               (verdict REAL only) bisect first-parent segments
  confirm              (converged bisect only) P C P C P C at culprit
  baseline             init, prepare base, prepare main, probe, unloaded,
                       loaded, parallel, verdict
  table                Markdown per-run table and per-commit summaries
  status               run counts, phase state, live busy-loop PID check

Environment:
  MEASURE_DIR          state directory; must be inside the repository and
                       git-ignored (default <repo>/.build/measure)
  MAIN_SHA_FIXED       full SHA that init records as MAIN_SHA instead of
                       resolving `main` (only to carry a session over)
  BISECT_DEADLINE      epoch seconds; bisect starts no new step at or after it

Exit codes: 0 ok, 1 usage/internal or phase stopped after an excluded run,
2 precondition, 3 run cap (40 slow runs), 4 build failure recorded,
5 busy-loop PIDs not verified exited, 6 phase not allowed yet.
EOF
}

die() {
    die_code="$1"; shift
    printf 'error: %s\n' "$*" >&2
    exit "$die_code"
}

note() {
    printf '%s\n' "$*" >&2
}

utc_now() {
    date -u +%Y-%m-%dT%H:%M:%SZ
}

CMD="${1:-}"
[ -n "$CMD" ] || { usage >&2; exit 1; }
if [ "$CMD" = help ] || [ "$CMD" = -h ] || [ "$CMD" = --help ]; then
    usage
    exit 0
fi

ORIG_PWD="$PWD"
ROOT=$(git rev-parse --show-toplevel) || die 1 "not inside a git repository"
cd "$ROOT"

# --- MEASURE_DIR resolution ---------------------------------------------------
if [ -n "${MEASURE_DIR:-}" ]; then
    case "$MEASURE_DIR" in
        /*) M="$MEASURE_DIR" ;;
        *) M="$ORIG_PWD/$MEASURE_DIR" ;;
    esac
else
    M="$ROOT/.build/measure"
fi
M="${M%/}"
case "/$M/" in
    */../*|*/./*) die 2 "MEASURE_DIR must not contain . or .. components: $M" ;;
esac
case "$M" in
    "$ROOT"/?*) ;;
    *) die 2 "MEASURE_DIR must be inside $ROOT: $M" ;;
esac
git check-ignore -q "$M/probe" || die 2 "MEASURE_DIR is not git-ignored: $M"

BASE8=$(printf '%.8s' "$BASE_SHA")

# --- small helpers --------------------------------------------------------------
sha8_of() {
    printf '%.8s' "$1"
}

session_get() {
    sed -n "s/^$1=//p" "$M/session.env"
}

load_now() {
    sysctl -n vm.loadavg 2>/dev/null | tr -d '{}' | awk '{print $1" "$2" "$3}'
}

free_kb() {
    df -k "$ROOT" | awk 'NR==2 {print $4}'
}

check_base_version() {
    versions=$(git show "$BASE_SHA:Noirpx.xcodeproj/project.pbxproj" | grep 'MARKETING_VERSION' || true)
    [ -n "$versions" ] || return 1
    printf '%s\n' "$versions" | awk -v want="$BASE_VERSION" '
        { line = $0; gsub(/[ \t;]/, "", line); if (line != "MARKETING_VERSION=" want) bad = 1 }
        END { exit bad ? 1 : 0 }'
}

check_test_diff() {
    git diff --quiet "$BASE_SHA" "$1" -- "$TEST_FILE"
}

# Prints "idx<TAB>sha<TAB>key<TAB>segment<TAB>is_rep" for C[0]=BASE..C[N]=main.
compute_candidates() {
    cc_main="$1"
    {
        printf '%s\n' "$BASE_SHA"
        git log --first-parent --reverse --format=%H "$BASE_SHA..$cc_main"
    } | while read -r cc_sha; do
        cc_key=$(git ls-tree "$cc_sha" -- Sources Tests Package.swift | awk -F'\t' '
            { split($1, meta, " "); h[$2] = meta[3] }
            END {
                s = ("Sources" in h) ? h["Sources"] : "-"
                t = ("Tests" in h) ? h["Tests"] : "-"
                p = ("Package.swift" in h) ? h["Package.swift"] : "-"
                print s " " t " " p
            }')
        printf '%s\t%s\n' "$cc_sha" "$cc_key"
    done | awk -F'\t' '
        BEGIN { OFS = "\t"; seg = -1 }
        { if ($2 != prev) { seg++; rep = 1 } else { rep = 0 }
          prev = $2; print NR - 1, $1, $2, seg, rep }'
}

cand_field() { # $1 = column name, $2 = match column, $3 = value
    awk -F'\t' -v want="$1" -v by="$2" -v val="$3" '
        NR == 1 { for (i = 1; i <= NF; i++) c[$i] = i; next }
        $c[by] == val { print $c[want]; exit }' "$M/candidates.tsv"
}

seg_rep() { # sha of the representative (first commit) of segment $1
    awk -F'\t' -v s="$1" 'NR > 1 && $4 == s && $5 == 1 { print $2; exit }' "$M/candidates.tsv"
}

seg_last() { # sha of the last commit of segment $1
    awk -F'\t' -v s="$1" 'NR > 1 && $4 == s { last = $2 } END { print last }' "$M/candidates.tsv"
}

idx_of() {
    i_val=$(cand_field idx sha "$1")
    printf '%s' "${i_val:-NA}"
}

role_sha() { # BASE | MAIN | PRED | CULPRIT -> full sha
    case "$1" in
        BASE) printf '%s' "$BASE_SHA" ;;
        MAIN) printf '%s' "$MAIN_SHA" ;;
        PRED) sed -n 's/^PRED=//p' "$M/bisect.result" ;;
        CULPRIT) sed -n 's/^CULPRIT=//p' "$M/bisect.result" ;;
        *) die 1 "unknown role $1" ;;
    esac
}

# --- lock, traps, busy loops --------------------------------------------------
LOCK_OWNED=0
LOOPS_ACTIVE=0

on_exit() {
    oe_rc=$?
    trap - EXIT INT TERM HUP
    if [ "$LOOPS_ACTIVE" -eq 1 ]; then
        stop_loops || oe_rc=5
    fi
    if [ "$LOCK_OWNED" -eq 1 ]; then
        rm -f "$M/.lock/pid"
        rmdir "$M/.lock" 2>/dev/null || true
    fi
    exit "$oe_rc"
}

take_lock() {
    if mkdir "$M/.lock" 2>/dev/null; then
        :
    else
        holder=$(cat "$M/.lock/pid" 2>/dev/null || true)
        if [ -n "$holder" ] && kill -0 "$holder" 2>/dev/null; then
            die 2 "lock held by live process $holder ($M/.lock)"
        fi
        note "taking over stale lock (holder ${holder:-unknown} is not running)"
    fi
    printf '%s\n' "$$" > "$M/.lock/pid"
    LOCK_OWNED=1
}

pid_alive() {
    kill -0 "$1" 2>/dev/null
}

stop_loops() {
    sl_failed=0
    [ -f "$M/loaded.pids" ] || { LOOPS_ACTIVE=0; return 0; }
    for sl_pid in $(cat "$M/loaded.pids"); do
        kill "$sl_pid" 2>/dev/null || true
    done
    for sl_pid in $(cat "$M/loaded.pids"); do
        wait "$sl_pid" 2>/dev/null || true
    done
    for sl_pid in $(cat "$M/loaded.pids"); do
        if pid_alive "$sl_pid"; then
            kill -9 "$sl_pid" 2>/dev/null || true
            sleep 1
            if pid_alive "$sl_pid"; then
                note "busy-loop PID $sl_pid still alive after kill -9"
                sl_failed=1
            fi
        fi
    done
    if [ "$sl_failed" -ne 0 ]; then
        return 5
    fi
    printf '%s\tverified-exited\t%s\n' "$(utc_now)" "$(tr '\n' ' ' < "$M/loaded.pids")" >> "$M/loaded.history"
    rm -f "$M/loaded.pids"
    LOOPS_ACTIVE=0
    return 0
}

start_loops() {
    sl_n=$(sysctl -n hw.ncpu)
    : > "$M/loaded.pids"
    LOOPS_ACTIVE=1
    sl_i=0
    while [ "$sl_i" -lt "$sl_n" ]; do
        yes > /dev/null &
        printf '%s\n' "$!" >> "$M/loaded.pids"
        sl_i=$((sl_i + 1))
    done
    printf '%s\tstarted\t%s\n' "$(utc_now)" "$(tr '\n' ' ' < "$M/loaded.pids")" >> "$M/loaded.history"
    note "started $sl_n busy loops; settling 10 s"
    sleep 10
}

handle_stale_pids() {
    [ -f "$M/loaded.pids" ] || return 0
    hs_failed=0
    for hs_pid in $(cat "$M/loaded.pids"); do
        hs_comm=$(ps -p "$hs_pid" -o comm= 2>/dev/null || true)
        hs_comm=$(basename "${hs_comm:-none}")
        if [ "$hs_comm" = yes ]; then
            kill "$hs_pid" 2>/dev/null || true
            sleep 1
            if pid_alive "$hs_pid"; then
                kill -9 "$hs_pid" 2>/dev/null || true
                sleep 1
            fi
            hs_comm=$(ps -p "$hs_pid" -o comm= 2>/dev/null || true)
            if [ -n "$hs_comm" ] && [ "$(basename "$hs_comm")" = yes ]; then
                hs_failed=1
            fi
        fi
    done
    [ "$hs_failed" -eq 0 ] || die 5 "stale busy-loop PIDs in $M/loaded.pids did not exit"
    printf '%s\tstale-cleared\t%s\n' "$(utc_now)" "$(tr '\n' ' ' < "$M/loaded.pids")" >> "$M/loaded.history"
    rm -f "$M/loaded.pids"
    note "cleared stale loaded.pids"
}

# --- session ------------------------------------------------------------------
require_session() {
    [ -f "$M/session.env" ] || die 2 "init not run for $M"
    [ "$(session_get BASE_SHA)" = "$BASE_SHA" ] || die 2 "session BASE_SHA mismatch"
    [ "$(session_get MEASURE_DIR)" = "$M" ] || die 2 "session MEASURE_DIR mismatch ($(session_get MEASURE_DIR) != $M)"
    MAIN_SHA=$(session_get MAIN_SHA)
    [ -n "$MAIN_SHA" ] || die 2 "session MAIN_SHA missing"
    MAIN8=$(sha8_of "$MAIN_SHA")
}

power_block() {
    {
        printf '=== power %s %s ===\n' "$1" "$(utc_now)"
        pb_out=$(pmset -g batt 2>&1) || pb_out="unavailable: rc=$?"
        printf 'pmset -g batt:\n%s\n' "$pb_out"
        pb_out=$(pmset -g 2>&1 | grep -i lowpowermode) || pb_out="unavailable: rc=$?"
        printf 'pmset -g | grep -i lowpowermode:\n%s\n' "$pb_out"
        pb_out=$(pmset -g therm 2>&1) || pb_out="unavailable: rc=$?"
        printf 'pmset -g therm:\n%s\n' "$pb_out"
        printf 'vm.loadavg: %s\n' "$(load_now)"
    } >> "$M/environment.txt"
}

runs_used() {
    if [ -f "$M/runs.started" ]; then
        awk 'NR > 1' "$M/runs.started" | wc -l | tr -d ' '
    else
        printf '0'
    fi
}

RESULTS_HEADER='seq	phase	role	sha8	idx	utc_start	load_before	utc_end	load_after	printed_ms	xctest_s	wall_s	rc	status	rebuilt	tests_total	tests_failed	log'

# A runs.started line without a results row is an interrupted run.
reconcile_interrupted() {
    [ -f "$M/runs.started" ] && [ -f "$M/results.tsv" ] || return 0
    awk -F'\t' 'NR == FNR { if (FNR > 1) have[$1] = 1; next }
        FNR > 1 && !($1 in have) { print }' "$M/results.tsv" "$M/runs.started" |
    while IFS="$(printf '\t')" read -r ri_seq ri_utc ri_phase ri_sha8 ri_idx ri_role; do
        ri_log=$(ls "$M/logs/$ri_seq"-* 2>/dev/null | head -n 1 || true)
        printf '%s\t%s\t%s\t%s\t%s\t%s\tNA\tNA\tNA\tNA\tNA\tNA\tNA\tinterrupted\tNA\tNA\tNA\t%s\n' \
            "$ri_seq" "$ri_phase" "$ri_role" "$ri_sha8" "$ri_idx" "$ri_utc" "${ri_log:-NA}" >> "$M/results.tsv"
        note "recorded interrupted run seq $ri_seq"
    done
}

start_command() { # common startup for state-changing commands
    require_session
    take_lock
    handle_stale_pids
    reconcile_interrupted
}

# --- build --------------------------------------------------------------------
src_dir() { printf '%s/src-%s' "$M" "$(sha8_of "$1")"; }
build_dir() { printf '%s/build-%s' "$M" "$(sha8_of "$1")"; }

resolve_target() {
    case "$1" in
        base) printf '%s' "$BASE_SHA" ;;
        main) printf '%s' "$MAIN_SHA" ;;
        *)
            printf '%s' "$1" | grep -Eq '^[0-9a-f]{40}$' || die 1 "prepare needs base, main or a full 40-hex SHA"
            git cat-file -e "$1^{commit}" 2>/dev/null || die 1 "not a commit: $1"
            printf '%s' "$1" ;;
    esac
}

role_of_sha() {
    if [ "$1" = "$BASE_SHA" ]; then printf 'BASE'
    elif [ "$1" = "$MAIN_SHA" ]; then printf 'MAIN'
    else printf '%s' "${2:-STEP}"
    fi
}

# prepare_sha <sha> <role>; returns 0 built, 4 recorded failure.
prepare_sha() {
    ps_sha="$1"; ps_role="$2"
    ps8=$(sha8_of "$ps_sha")
    ps_src=$(src_dir "$ps_sha"); ps_build=$(build_dir "$ps_sha")
    if [ -f "$ps_build/.measure-built" ] && [ -f "$ps_src/Package.swift" ]; then
        note "prepare $ps8: already built"
        return 0
    fi
    ps_prev=$(awk -F'\t' -v s="$ps_sha" 'NR > 1 && $3 == s && ($5 == "build-fail" || $5 == "test-differs") { print $5 }' "$M/builds.tsv" | tail -n 1)
    if [ -n "$ps_prev" ]; then
        note "prepare $ps8: recorded $ps_prev; not rebuilding"
        return 4
    fi
    ps_free=$(free_kb)
    [ "$ps_free" -ge "$MIN_FREE_KB" ] || die 2 "less than 10 GB free ($ps_free KB available)"
    ps_t0=$(date +%s)
    if [ -e "$ps_src" ]; then
        case "$ps8" in
            *[!0-9a-f]*|'') die 1 "refusing to remove $ps_src: '$ps8' is not lowercase hex" ;;
        esac
        [ ${#ps8} -eq 8 ] || die 1 "refusing to remove $ps_src: '$ps8' is not 8 characters"
        [ -n "$M" ] || die 1 "refusing to remove $ps_src: empty measure dir"
        rm -rf "$ps_src"
    fi
    git archive --format=tar -o "$M/src-$ps8.tar" "$ps_sha"
    mkdir -p "$ps_src"
    tar -x -f "$M/src-$ps8.tar" -C "$ps_src"
    rm -f "$M/src-$ps8.tar"
    [ -f "$ps_src/Package.swift" ] && [ -f "$ps_src/$TEST_FILE" ] || die 1 "extracted tree $ps_src lacks Package.swift or $TEST_FILE"
    ps_blob=$(git rev-parse "$ps_sha:$TEST_FILE")
    ps_base_blob=$(git rev-parse "$BASE_SHA:$TEST_FILE")
    if [ "$ps_blob" != "$ps_base_blob" ]; then
        printf '%s\t%s\t%s\t%s\ttest-differs\t0\tNA\n' "$(utc_now)" "$ps8" "$ps_sha" "$ps_role" >> "$M/builds.tsv"
        note "prepare $ps8: watchdog test blob differs from BASE"
        return 4
    fi
    # The build goes through `swift test` (with a filter that matches nothing)
    # because `swift build --build-tests -c release` does not enable
    # testability, so @testable imports fail; `swift test -c release` builds
    # exactly the products the timed runs use.
    note "prepare $ps8: building (release, tests) -> logs/build-$ps8.log"
    ps_rc=0
    swift test -c release --package-path "$ps_src" --scratch-path "$ps_build" --filter 'MeasurePreflightNoSuchTest' > "$M/logs/build-$ps8.log" 2>&1 || ps_rc=$?
    if [ "$ps_rc" -ne 0 ] || grep -q '^error: ' "$M/logs/build-$ps8.log"; then
        printf '%s\t%s\t%s\t%s\tbuild-fail\t%s\tlogs/build-%s.log\n' "$(utc_now)" "$ps8" "$ps_sha" "$ps_role" "$(( $(date +%s) - ps_t0 ))" "$ps8" >> "$M/builds.tsv"
        note "prepare $ps8: build failed (rc=$ps_rc)"
        return 4
    fi
    swift test -c release --package-path "$ps_src" --scratch-path "$ps_build" --filter 'MeasurePreflightNoSuchTest' > "$M/logs/preflight-$ps8.log" 2>&1 || true
    touch "$ps_build/.measure-built"
    printf '%s\t%s\t%s\t%s\tbuilt\t%s\tlogs/build-%s.log\n' "$(utc_now)" "$ps8" "$ps_sha" "$ps_role" "$(( $(date +%s) - ps_t0 ))" "$ps8" >> "$M/builds.tsv"
    note "prepare $ps8: built in $(( $(date +%s) - ps_t0 )) s"
    return 0
}

# --- one slow run -------------------------------------------------------------
LAST_STATUS=""

is_excluded() { # $1 status, $2 mode
    case "$1" in
        error|interrupted) return 0 ;;
        parse-error) [ "$2" = parallel ] && return 1; return 0 ;;
        *) return 1 ;;
    esac
}

# slow_run <phase> <role> <sha> <isolated|parallel> [extra-flags]
slow_run() {
    sr_phase="$1"; sr_role="$2"; sr_sha="$3"; sr_mode="$4"; sr_extra="${5:-}"
    sr8=$(sha8_of "$sr_sha")
    sr_src=$(src_dir "$sr_sha"); sr_build=$(build_dir "$sr_sha")
    [ -f "$sr_build/.measure-built" ] || die 2 "$sr8 is not prepared"
    sr_used=$(runs_used)
    [ "$sr_used" -lt "$RUN_CAP" ] || die 3 "run cap reached ($sr_used/$RUN_CAP)"
    sr_seq=$((sr_used + 1))
    sr_idx=$(idx_of "$sr_sha")
    sr_log="logs/$sr_seq-$sr_phase-$sr_role-$sr8.log"
    sr_xml="logs/$sr_seq-parallel-$sr_role-$sr8.xml"
    sr_utc0=$(utc_now)
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$sr_seq" "$sr_utc0" "$sr_phase" "$sr8" "$sr_idx" "$sr_role" >> "$M/runs.started"
    : > "$M/.run-stamp"
    sr_load0=$(load_now)
    sr_t0=$(date +%s)
    sr_rc=0
    note "run $sr_seq: $sr_phase $sr_role $sr8 ($sr_mode) -> $sr_log"
    if [ "$sr_mode" = parallel ]; then
        # shellcheck disable=SC2086
        swift test --parallel -c release --package-path "$sr_src" --scratch-path "$sr_build" --xunit-output "$M/$sr_xml" $sr_extra > "$M/$sr_log" 2>&1 || sr_rc=$?
    else
        swift test -c release --package-path "$sr_src" --scratch-path "$sr_build" --filter "$TEST_FILTER" > "$M/$sr_log" 2>&1 || sr_rc=$?
    fi
    sr_t1=$(date +%s)
    sr_utc1=$(utc_now)
    sr_load1=$(load_now)

    sr_values=$(grep -Eo 'FireOverOil: [0-9]+(\.[0-9]+)?([eE][+-]?[0-9]+)? ms' "$M/$sr_log" | sed 's/^FireOverOil: //; s/ ms$//' | sort -u || true)
    sr_count=$(printf '%s' "$sr_values" | grep -c . || true)
    if [ "$sr_count" -eq 1 ]; then sr_ms="$sr_values"; else sr_ms=NA; fi

    sr_total=NA; sr_failed=NA
    if [ "$sr_mode" = parallel ]; then
        sr_xct=NA
        if [ -f "$M/$sr_xml" ]; then
            sr_xct=$(awk -v want="$TEST_NAME" '
                /<testcase[ >]/ {
                    line = $0; name = ""; t = ""
                    if (match(line, /[ \t>]name="[^"]*"/)) name = substr(line, RSTART + 7, RLENGTH - 8)
                    if (match(line, /time="[^"]*"/)) t = substr(line, RSTART + 6, RLENGTH - 7)
                    if (name == want && t != "") { print t; exit }
                }' "$M/$sr_xml")
            sr_total=$(grep -o '<testcase' "$M/$sr_xml" | wc -l | tr -d ' ')
            sr_failed=$(grep -o '<failure' "$M/$sr_xml" | wc -l | tr -d ' ')
        fi
        [ -n "$sr_xct" ] || sr_xct=NA
    else
        sr_xct=$(grep -Eo "${TEST_NAME}\]' (passed|failed) \(([0-9.]+) seconds\)" "$M/$sr_log" | sed -E 's/.*\(([0-9.]+) seconds\)/\1/' | head -n 1 || true)
        [ -n "$sr_xct" ] || sr_xct=NA
    fi

    # rebuilt: an object file in the scratch build directory was written
    # during this run. Build progress lines are not used: this build system
    # names targets ("[1 / 3] GamePersistence") even when they are up to date.
    if [ -n "$(find "$sr_build" -name '*.o' -newer "$M/.run-stamp" -print 2>/dev/null | head -n 1)" ]; then
        sr_rebuilt=yes
    else
        sr_rebuilt=no
    fi

    if [ "$sr_ms" = NA ]; then
        sr_status=parse-error
    elif [ "$sr_mode" = parallel ]; then
        if [ "$sr_rc" -eq 0 ]; then sr_status=ok; else sr_status=suite-fail; fi
    elif [ "$sr_rc" -eq 0 ]; then
        sr_status=ok
    elif awk -v v="$sr_ms" -v b="$BUDGET_MS" 'BEGIN { exit (v + 0 >= b) ? 0 : 1 }'; then
        sr_status=assert-fail
    else
        sr_status=error
    fi

    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$sr_seq" "$sr_phase" "$sr_role" "$sr8" "$sr_idx" "$sr_utc0" "$sr_load0" "$sr_utc1" "$sr_load1" \
        "$sr_ms" "$sr_xct" "$((sr_t1 - sr_t0))" "$sr_rc" "$sr_status" "$sr_rebuilt" "$sr_total" "$sr_failed" "$sr_log" >> "$M/results.tsv"
    note "run $sr_seq: printed_ms=$sr_ms status=$sr_status rc=$sr_rc wall=$((sr_t1 - sr_t0))s load=$sr_load0 -> $sr_load1"
    LAST_STATUS="$sr_status"
}

# next_slot <phase> <slot roles> <final statuses>: DONE | RUN <role> <fails> |
# STOP <role> | MISMATCH <row>. Rows beyond the slot list belong to slots a
# growing phase (unloaded extension pairs) appends later.
next_slot() {
    awk -F'\t' -v phase="$1" -v slots="$2" -v finals="$3" '
        NR == 1 { for (i = 1; i <= NF; i++) c[$i] = i; next }
        $c["phase"] == phase { n++; role[n] = $c["role"]; st[n] = $c["status"] }
        END {
            ns = split(slots, s, " "); nf = split(finals, f, " ")
            for (i = 1; i <= nf; i++) fin[f[i]] = 1
            p = 1
            for (k = 1; k <= ns; k++) {
                fails = 0; done = 0
                while (p <= n && !done) {
                    if (role[p] != s[k]) { print "MISMATCH " p; exit }
                    if (st[p] in fin) done = 1; else fails++
                    p++
                    if (!done && fails >= 2) { print "STOP " s[k]; exit }
                }
                if (!done) { print "RUN " s[k] " " fails; exit }
            }
            print "DONE"
        }' "$M/results.tsv"
}

# run_slots <phase> <slots> <mode> <final statuses> [extra]; 0 when all done.
run_slots() {
    rs_phase="$1"; rs_slots="$2"; rs_mode="$3"; rs_finals="$4"; rs_extra="${5:-}"
    while :; do
        rs_next=$(next_slot "$rs_phase" "$rs_slots" "$rs_finals")
        case "$rs_next" in
            DONE) return 0 ;;
            RUN*)
                set -- $rs_next
                slow_run "$rs_phase" "$2" "$(role_sha "$2")" "$rs_mode" "$rs_extra"
                if is_excluded "$LAST_STATUS" "$rs_mode"; then
                    die 1 "$rs_phase: run excluded ($LAST_STATUS); rerun the command once to retry this slot"
                fi ;;
            STOP*) die 1 "$rs_phase: slot ${rs_next#STOP } excluded twice; phase stopped" ;;
            *) die 1 "$rs_phase: results do not match the schedule ($rs_next)" ;;
        esac
    done
}

# --- statistics -----------------------------------------------------------------
# compute_stats <phase> <roleA> <roleB> [limit]: key=value lines over valid
# rows (status ok or assert-fail); limit > 0 uses only the first <limit> valid
# rows per role, so an evaluation replays identically on resume.
compute_stats() {
    awk -F'\t' -v phase="$1" -v ra="$2" -v rb="$3" -v lim="${4:-0}" '
        function isort(a, n,   i, j, t) { for (i = 2; i <= n; i++) { t = a[i]; j = i - 1; while (j >= 1 && a[j] > t) { a[j + 1] = a[j]; j-- } a[j + 1] = t } }
        function med(a, n) { return (n % 2 == 1) ? a[(n + 1) / 2] : (a[n / 2] + a[n / 2 + 1]) / 2 }
        NR == 1 { for (i = 1; i <= NF; i++) c[$i] = i; next }
        $c["phase"] == phase && ($c["status"] == "ok" || $c["status"] == "assert-fail") {
            if ($c["role"] == ra && (lim == 0 || na < lim)) a[++na] = $c["printed_ms"] + 0
            else if ($c["role"] == rb && (lim == 0 || nb < lim)) b[++nb] = $c["printed_ms"] + 0
        }
        END {
            printf "n_%s=%d\nn_%s=%d\n", ra, na, rb, nb
            if (na == 0 || nb == 0) { print "complete=0"; exit }
            isort(a, na); isort(b, nb)
            ma = med(a, na); mb = med(b, nb)
            sa = (a[na] - a[1]) / ma; sb = (b[nb] - b[1]) / mb
            ratio = mb / ma
            disjoint = (b[1] > a[na]) ? 1 : 0
            high = (sa > 0.15 || sb > 0.15) ? 1 : 0
            if (ratio >= 1.20 && disjoint) cls = "REAL"
            else if (ratio < 1.10 || (!disjoint && ratio < 1.20)) cls = "NOT_FOUND"
            else cls = "UNRESOLVED"
            printf "complete=1\n"
            printf "median_%s=%.4f\nmedian_%s=%.4f\n", ra, ma, rb, mb
            printf "min_%s=%.4f\nmax_%s=%.4f\nmin_%s=%.4f\nmax_%s=%.4f\n", ra, a[1], ra, a[na], rb, b[1], rb, b[nb]
            printf "spread_%s=%.4f\nspread_%s=%.4f\n", ra, sa, rb, sb
            printf "ratio=%.4f\ndisjoint=%d\nhigh_spread=%d\nclass=%s\n", ratio, disjoint, high, cls
            printf "line_L=%.4f\n", sqrt(ma * mb)
            pairs = (na < nb ? na : nb) - 3
            if (pairs < 0) pairs = 0
            printf "extension_pairs=%d\n", pairs
        }' "$M/results.tsv"
}

stats_get() { # $1 = stats text, $2 = key
    printf '%s\n' "$1" | sed -n "s/^$2=//p"
}

write_verdict() {
    wv_stats=$(compute_stats unloaded BASE MAIN)
    wv_nb=$(stats_get "$wv_stats" n_BASE); wv_nm=$(stats_get "$wv_stats" n_MAIN)
    wv_class=$(stats_get "$wv_stats" class); wv_high=$(stats_get "$wv_stats" high_spread)
    if [ "$wv_nb" -lt 3 ] || [ "$wv_nm" -lt 3 ]; then
        wv_verdict=INCONCLUSIVE; wv_note="insufficient valid runs"
    elif [ "$wv_class" = UNRESOLVED ]; then
        wv_verdict=INCONCLUSIVE; wv_note="unresolved after extension"
    else
        wv_verdict="$wv_class"; wv_note=""
    fi
    if [ "${wv_high:-0}" = 1 ]; then
        wv_note="${wv_note:+$wv_note; }HIGH SPREAD"
    fi
    {
        printf '%s\n' "$wv_stats" | grep -v '^complete='
        printf 'verdict=%s\nnote=%s\nwritten_utc=%s\n' "$wv_verdict" "$wv_note" "$(utc_now)"
    } > "$M/verdict.txt"
    cat "$M/verdict.txt"
}

# --- phases -------------------------------------------------------------------
VALID_ISOLATED='ok assert-fail'

cmd_init() {
    check_base_version || die 2 "BASE $BASE_SHA does not carry MARKETING_VERSION $BASE_VERSION in every line"
    if [ -f "$M/session.env" ]; then
        require_session
        check_test_diff "$MAIN_SHA" || die 2 "$TEST_FILE differs between BASE and MAIN"
        note "session exists (MAIN_SHA=$MAIN_SHA); verified"
        return 0
    fi
    if [ -n "${MAIN_SHA_FIXED:-}" ]; then
        printf '%s' "$MAIN_SHA_FIXED" | grep -Eq '^[0-9a-f]{40}$' || die 2 "MAIN_SHA_FIXED must be a full SHA"
        git cat-file -e "$MAIN_SHA_FIXED^{commit}" 2>/dev/null || die 2 "MAIN_SHA_FIXED is not a commit"
        MAIN_SHA="$MAIN_SHA_FIXED"
    else
        MAIN_SHA=$(git rev-parse --verify 'main^{commit}')
    fi
    check_test_diff "$MAIN_SHA" || die 2 "$TEST_FILE differs between BASE and MAIN"
    mkdir -p "$M/logs"
    take_lock
    {
        printf 'MAIN_SHA=%s\n' "$MAIN_SHA"
        printf 'BASE_SHA=%s\n' "$BASE_SHA"
        printf 'HEAD_AT_INIT=%s\n' "$(git rev-parse HEAD)"
        printf 'NCPU=%s\n' "$(sysctl -n hw.ncpu)"
        printf 'INIT_UTC=%s\n' "$(utc_now)"
        printf 'MEASURE_DIR=%s\n' "$M"
        printf 'NOIRPX_SLOW_TESTS_AT_INIT=%s\n' "$SLOW_ENV_AT_START"
    } > "$M/session.env"
    MAIN8=$(sha8_of "$MAIN_SHA")
    {
        printf '=== environment %s ===\n' "$(utc_now)"
        for ie_cmd in 'swift --version' 'xcodebuild -version' 'xcode-select -p' 'uname -m' 'sw_vers' \
            'sysctl machdep.cpu.brand_string hw.ncpu hw.perflevel0.logicalcpu hw.perflevel1.logicalcpu hw.memsize'; do
            ie_out=$($ie_cmd 2>&1) || ie_out="unavailable: rc=$?"
            printf '$ %s\n%s\n' "$ie_cmd" "$ie_out"
        done
        printf '$ df -k %s\n%s\n' "$ROOT" "$(df -k "$ROOT")"
        printf 'NOIRPX_SLOW_TESTS at start: %s (unset by the script)\n' "$SLOW_ENV_AT_START"
    } > "$M/environment.txt"
    power_block init
    {
        printf 'idx\tsha\tkey\tsegment\tis_rep\n'
        compute_candidates "$MAIN_SHA"
    } > "$M/candidates.tsv"
    printf 'utc\tsha8\tsha\trole\tstatus\telapsed_s\tlog\n' > "$M/builds.tsv"
    printf 'seq\tutc\tphase\tsha8\tidx\trole\n' > "$M/runs.started"
    printf '%s\n' "$RESULTS_HEADER" > "$M/results.tsv"
    ic_n=$(awk 'NR > 1' "$M/candidates.tsv" | wc -l | tr -d ' ')
    ic_k=$(awk -F'\t' 'NR > 1 { s = $4 } END { print s }' "$M/candidates.tsv")
    note "init: MAIN_SHA=$MAIN_SHA candidates C[0..$((ic_n - 1))], segments S[0..$ic_k]"
}

cmd_prepare() {
    cp_sha=$(resolve_target "$1")
    prepare_sha "$cp_sha" "$(role_of_sha "$cp_sha" STEP)" || exit $?
}

cmd_probe() {
    [ -f "$M/probe.txt" ] && { note "probe: already done"; cat "$M/probe.txt"; return 0; }
    pr_src=$(src_dir "$MAIN_SHA"); pr_build=$(build_dir "$MAIN_SHA")
    [ -f "$pr_build/.measure-built" ] || die 6 "probe needs MAIN prepared"
    power_block probe
    pr_file="$pr_src/Tests/SimulationCoreTests/SaveCodecTests.swift"
    if ! grep -q 'func testTickZeroRoundTripKeepsCommandsAndAdvancesIdentically' "$pr_file" 2>/dev/null ||
       ! grep -q "print(\"$PROBE_MARKER" "$pr_file" 2>/dev/null; then
        printf 'PLAIN_VISIBLE=untested\nVERBOSE_VISIBLE=untested\nPARALLEL_EXTRA=--verbose\nREASON=probe test absent; visibility decided by the parallel run itself\n' > "$M/probe.txt"
        cat "$M/probe.txt"
        return 0
    fi
    swift test --parallel -c release --package-path "$pr_src" --scratch-path "$pr_build" --filter "$PROBE_FILTER" > "$M/logs/probe-plain.log" 2>&1 || true
    if grep -q "$PROBE_MARKER" "$M/logs/probe-plain.log"; then pr_plain=yes; else pr_plain=no; fi
    swift test --parallel -c release --package-path "$pr_src" --scratch-path "$pr_build" --filter "$PROBE_FILTER" --verbose > "$M/logs/probe-verbose.log" 2>&1 || true
    if grep -q "$PROBE_MARKER" "$M/logs/probe-verbose.log"; then pr_verbose=yes; else pr_verbose=no; fi
    if [ "$pr_plain" = yes ]; then
        pr_extra=''; pr_reason='plain --parallel output shows passing-test prints'
    elif [ "$pr_verbose" = yes ]; then
        pr_extra='--verbose'; pr_reason='passing-test prints visible only with --verbose'
    else
        pr_extra='UNOBTAINABLE'; pr_reason='passing-test prints absent from logs/probe-plain.log and logs/probe-verbose.log'
    fi
    printf 'PLAIN_VISIBLE=%s\nVERBOSE_VISIBLE=%s\nPARALLEL_EXTRA=%s\nREASON=%s\n' "$pr_plain" "$pr_verbose" "$pr_extra" "$pr_reason" > "$M/probe.txt"
    cat "$M/probe.txt"
}

cmd_unloaded() {
    for cu_role in BASE MAIN; do
        [ -f "$(build_dir "$(role_sha "$cu_role")")/.measure-built" ] || die 6 "unloaded needs $cu_role prepared"
    done
    power_block unloaded
    cu_slots='BASE MAIN BASE MAIN BASE MAIN'
    cu_ext=0
    while :; do
        run_slots unloaded "$cu_slots" isolated "$VALID_ISOLATED"
        cu_stats=$(compute_stats unloaded BASE MAIN "$((3 + cu_ext))")
        cu_class=$(stats_get "$cu_stats" class)
        cu_high=$(stats_get "$cu_stats" high_spread)
        note "unloaded evaluation after $((3 + cu_ext)) pairs: class=$cu_class high_spread=$cu_high ratio=$(stats_get "$cu_stats" ratio) disjoint=$(stats_get "$cu_stats" disjoint)"
        if { [ "$cu_class" = UNRESOLVED ] || [ "$cu_high" = 1 ]; } && [ "$cu_ext" -lt 2 ]; then
            cu_ext=$((cu_ext + 1))
            cu_slots="$cu_slots BASE MAIN"
            continue
        fi
        break
    done
    write_verdict
}

cmd_loaded() {
    [ -f "$M/verdict.txt" ] || die 6 "loaded needs the unloaded phase (verdict.txt)"
    cl_slots='BASE MAIN BASE MAIN'
    cl_next=$(next_slot loaded "$cl_slots" "$VALID_ISOLATED")
    [ "$cl_next" = DONE ] && { note "loaded: done"; return 0; }
    power_block loaded
    start_loops
    run_slots loaded "$cl_slots" isolated "$VALID_ISOLATED"
    stop_loops || die 5 "busy-loop PIDs not verified exited"
    note "loaded: busy loops stopped and verified exited"
}

cmd_parallel() {
    [ -f "$M/probe.txt" ] || die 6 "parallel needs probe"
    cpl_extra=$(sed -n 's/^PARALLEL_EXTRA=//p' "$M/probe.txt")
    if [ "$cpl_extra" = UNOBTAINABLE ]; then
        printf 'parallel: no runs; FireOverOil print unobtainable under --parallel: %s\n' \
            "$(sed -n 's/^REASON=//p' "$M/probe.txt")" | tee "$M/parallel.txt"
        return 0
    fi
    power_block parallel
    run_slots parallel 'BASE MAIN' parallel 'ok suite-fail parse-error' "$cpl_extra"
}

cmd_verdict() {
    write_verdict
}

# bisect.tsv replay: sets BI_LO BI_HI BI_STEPS BI_REPEATS BI_BAD (unbuildable segments)
bisect_replay() {
    BI_LO=0; BI_HI="$1"; BI_STEPS=0; BI_REPEATS=0; BI_BAD=' '
    eval "$(awk -F'\t' -v lo=0 -v hi="$1" '
        NR == 1 { next }
        $10 == "bad" { hi = $4; steps++ }
        $10 == "good" { lo = $4; steps++ }
        $9 == "yes" { reps++ }
        $10 == "unbuildable" { bad = bad $4 " " }
        END { printf "BI_LO=%d; BI_HI=%d; BI_STEPS=%d; BI_REPEATS=%d; BI_BAD=\" %s\"\n", lo, hi, steps, reps, bad }' "$M/bisect.tsv")"
}

prune_trees() {
    pt_keep=" $BASE8 $MAIN8 $(sha8_of "$(seg_rep "$BI_LO")") $(sha8_of "$(seg_rep "$BI_HI")") "
    for pt_path in "$M"/src-* "$M"/build-*; do
        [ -e "$pt_path" ] || continue
        pt_name=$(basename "$pt_path")
        pt_s8=${pt_name#*-}
        case "$pt_keep" in *" $pt_s8 "*) continue ;; esac
        if [ "$pt_path" = "$M/src-$pt_s8" ] || [ "$pt_path" = "$M/build-$pt_s8" ]; then
            rm -rf "$pt_path"
            note "pruned $pt_name"
        fi
    done
}

bisect_finish() { # $1 converged|bracket, $2 reason
    if [ "$1" = converged ]; then
        bf_culprit=$(seg_rep "$BI_HI")
        bf_cidx=$(idx_of "$bf_culprit")
        bf_pred=$(cand_field sha idx "$((bf_cidx - 1))")
        {
            printf 'RESULT=converged\nCULPRIT=%s\nCULPRIT_IDX=%s\nPRED=%s\nPRED_IDX=%s\n' "$bf_culprit" "$bf_cidx" "$bf_pred" "$((bf_cidx - 1))"
            printf 'SEG_LO=%s\nSEG_HI=%s\nSTEPS=%s\nREPEATS=%s\nREASON=%s\n' "$BI_LO" "$BI_HI" "$BI_STEPS" "$BI_REPEATS" "$2"
        } > "$M/bisect.result"
        cat "$M/bisect.result"
        prepare_sha "$bf_pred" PRED || exit $?
    else
        {
            printf 'RESULT=bracket\nBRACKET_LO=%s\nBRACKET_HI=%s\n' "$(seg_last "$BI_LO")" "$(seg_rep "$BI_HI")"
            printf 'SEG_LO=%s\nSEG_HI=%s\nSTEPS=%s\nREPEATS=%s\nREASON=%s\n' "$BI_LO" "$BI_HI" "$BI_STEPS" "$BI_REPEATS" "$2"
        } > "$M/bisect.result"
        cat "$M/bisect.result"
    fi
}

cmd_bisect() {
    [ -f "$M/verdict.txt" ] || die 6 "bisect needs verdict.txt"
    [ "$(sed -n 's/^verdict=//p' "$M/verdict.txt")" = REAL ] || die 6 "bisect runs only when the verdict is REAL"
    [ -f "$M/bisect.result" ] && { note "bisect: finished"; cat "$M/bisect.result"; return 0; }
    cb_L=$(sed -n 's/^line_L=//p' "$M/verdict.txt")
    cb_K=$(awk -F'\t' 'NR > 1 { s = $4 } END { print s }' "$M/candidates.tsv")
    [ -f "$M/bisect.tsv" ] || printf 'step\tseg_lo\tseg_hi\tseg_mid\tsha8\tvalue1\tvalue2\tused\trepeat\tclass\tnote\n' > "$M/bisect.tsv"
    power_block bisect
    while :; do
        bisect_replay "$cb_K"
        if [ $((BI_HI - BI_LO)) -le 1 ]; then bisect_finish converged "segments adjacent"; return 0; fi
        if [ "$BI_STEPS" -ge "$BISECT_MAX_STEPS" ]; then bisect_finish bracket "step limit $BISECT_MAX_STEPS"; return 0; fi
        cb_mid=$(( (BI_LO + BI_HI) / 2 ))
        cb_seg=''
        for cb_c in "$cb_mid" "$((cb_mid + 1))" "$((cb_mid - 1))"; do
            [ "$cb_c" -gt "$BI_LO" ] && [ "$cb_c" -lt "$BI_HI" ] || continue
            case "$BI_BAD" in *" $cb_c "*) continue ;; esac
            cb_seg="$cb_c"; break
        done
        if [ -z "$cb_seg" ]; then bisect_finish bracket "no buildable segment near the midpoint"; return 0; fi
        cb_sha=$(seg_rep "$cb_seg"); cb8=$(sha8_of "$cb_sha")
        cb_vals=$(awk -F'\t' -v s="$cb8" 'NR > 1 && $2 == "bisect" && $4 == s && ($14 == "ok" || $14 == "assert-fail") { print $10 }' "$M/results.tsv")
        cb_nv=$(printf '%s' "$cb_vals" | grep -c . || true)
        if [ "$cb_nv" -eq 0 ]; then
            if [ -n "${BISECT_DEADLINE:-}" ] && [ "$(date +%s)" -ge "$BISECT_DEADLINE" ]; then
                bisect_finish bracket "time deadline reached before step $((BI_STEPS + 1))"; return 0
            fi
            cb_rc=0
            prepare_sha "$cb_sha" STEP || cb_rc=$?
            if [ "$cb_rc" -eq 4 ]; then
                printf '%s\t%s\t%s\t%s\t%s\tNA\tNA\tNA\tno\tunbuildable\t%s\n' "$((BI_STEPS + 1))" "$BI_LO" "$BI_HI" "$cb_seg" "$cb8" \
                    "$(awk -F'\t' -v s="$cb_sha" 'NR > 1 && $3 == s { st = $5 } END { print st }' "$M/builds.tsv")" >> "$M/bisect.tsv"
                continue
            fi
            [ "$cb_rc" -eq 0 ] || exit "$cb_rc"
            cb_excl=$(awk -F'\t' -v s="$cb8" 'NR > 1 && $2 == "bisect" && $4 == s && !($14 == "ok" || $14 == "assert-fail") { n++ } END { print n + 0 }' "$M/results.tsv")
            [ "$cb_excl" -lt 2 ] || die 1 "bisect: $cb8 excluded twice; stopped"
            slow_run bisect STEP "$cb_sha" isolated
            is_excluded "$LAST_STATUS" isolated && die 1 "bisect: run excluded ($LAST_STATUS); rerun once to retry"
            continue
        fi
        cb_v1=$(printf '%s\n' "$cb_vals" | sed -n 1p)
        cb_near=$(awk -v v="$cb_v1" -v l="$cb_L" 'BEGIN { d = (v - l) / l; if (d < 0) d = -d; print (d <= 0.10) ? 1 : 0 }')
        if [ "$cb_near" = 1 ] && [ "$BI_REPEATS" -lt "$BISECT_MAX_REPEATS" ] && [ "$cb_nv" -lt 2 ]; then
            slow_run bisect STEP "$cb_sha" isolated
            is_excluded "$LAST_STATUS" isolated && die 1 "bisect: repeat run excluded ($LAST_STATUS); rerun once to retry"
            continue
        fi
        if [ "$cb_near" = 1 ] && [ "$cb_nv" -ge 2 ]; then
            cb_v2=$(printf '%s\n' "$cb_vals" | sed -n 2p); cb_rep=yes; cb_note=''
            cb_v=$(awk -v a="$cb_v1" -v b="$cb_v2" 'BEGIN { printf "%.4f", (a + b) / 2 }')
        else
            cb_v2=NA; cb_rep=no; cb_v="$cb_v1"
            if [ "$cb_near" = 1 ]; then cb_note=near-line-no-repeat; else cb_note=''; fi
        fi
        if awk -v v="$cb_v" -v l="$cb_L" 'BEGIN { exit (v + 0 > l + 0) ? 0 : 1 }'; then cb_class=bad; else cb_class=good; fi
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$((BI_STEPS + 1))" "$BI_LO" "$BI_HI" "$cb_seg" "$cb8" "$cb_v1" "$cb_v2" "$cb_v" "$cb_rep" "$cb_class" "$cb_note" >> "$M/bisect.tsv"
        note "bisect step $((BI_STEPS + 1)): segment $cb_seg ($cb8) = $cb_v ms vs L $cb_L -> $cb_class"
        bisect_replay "$cb_K"
        prune_trees
    done
}

cmd_confirm() {
    [ -f "$M/bisect.result" ] && [ "$(sed -n 's/^RESULT=//p' "$M/bisect.result")" = converged ] || die 6 "confirm needs a converged bisect"
    for cf_role in PRED CULPRIT; do
        [ -f "$(build_dir "$(role_sha "$cf_role")")/.measure-built" ] || prepare_sha "$(role_sha "$cf_role")" "$cf_role" || exit $?
    done
    power_block confirm
    run_slots confirm 'PRED CULPRIT PRED CULPRIT PRED CULPRIT' isolated "$VALID_ISOLATED"
    cf_stats=$(compute_stats confirm PRED CULPRIT)
    cf_L=$(sed -n 's/^line_L=//p' "$M/verdict.txt")
    cf_mb=$(sed -n 's/^median_BASE=//p' "$M/verdict.txt"); cf_mm=$(sed -n 's/^median_MAIN=//p' "$M/verdict.txt")
    {
        printf '%s\n' "$cf_stats" | grep -v -e '^complete=' -e '^class=' -e '^line_L=' -e '^extension_pairs=' -e '^high_spread=' -e '^disjoint='
        printf '%s\n' "$cf_stats" | awk -F= -v L="$cf_L" -v mb="$cf_mb" -v mm="$cf_mm" '
            { v[$1] = $2 }
            END {
                mc = v["median_CULPRIT"]; mp = v["median_PRED"]
                confirmed = (mc + 0 > L + 0 && mp + 0 <= L + 0 && v["min_CULPRIT"] + 0 > v["max_PRED"] + 0) ? 1 : 0
                single = (confirmed && mc / mp >= 1.10) ? 1 : 0
                printf "line_L=%.4f\nconfirmed=%d\nsingle_cause=%d\nculprit_over_pred=%.4f\nshare=%.4f\n", L, confirmed, single, mc / mp, (mc - mp) / (mm - mb)
            }'
    } > "$M/confirm.txt"
    cat "$M/confirm.txt"
}

cmd_table() {
    [ -f "$M/results.tsv" ] || die 2 "no results"
    awk -F'\t' '
        NR == 1 { for (i = 1; i <= NF; i++) c[$i] = i
            print "| seq | phase | role | commit | idx | UTC start | load before | load after | printed ms | XCTest s | wall s | rc | status | rebuilt | tests total/failed |"
            print "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|"; next }
        { tf = ($c["tests_total"] == "NA") ? "-" : $c["tests_total"] "/" $c["tests_failed"]
          printf "| %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s |\n",
            $c["seq"], $c["phase"], $c["role"], $c["sha8"], $c["idx"], $c["utc_start"], $c["load_before"], $c["load_after"],
            $c["printed_ms"], $c["xctest_s"], $c["wall_s"], $c["rc"], $c["status"], $c["rebuilt"], tf }' "$M/results.tsv"
    printf '\nPer-commit medians of printed ms (valid rows) and ratio to the unloaded median:\n\n'
    printf '| commit | phase | n | median ms | %% of 45000 | / unloaded median |\n|---|---|---|---|---|---|\n'
    awk -F'\t' '
        function isort(a, n,   i, j, t) { for (i = 2; i <= n; i++) { t = a[i]; j = i - 1; while (j >= 1 && a[j] > t) { a[j + 1] = a[j]; j-- } a[j + 1] = t } }
        NR == 1 { for (i = 1; i <= NF; i++) c[$i] = i; next }
        $c["status"] == "ok" || $c["status"] == "assert-fail" || $c["status"] == "suite-fail" {
            k = $c["sha8"] SUBSEP $c["phase"]
            if (!(k in n)) order[++no] = k
            v[k, ++n[k]] = $c["printed_ms"] + 0
        }
        END {
            for (o = 1; o <= no; o++) {
                k = order[o]; m = n[k]; delete a
                for (i = 1; i <= m; i++) a[i] = v[k, i]
                isort(a, m); med[k] = (m % 2 == 1) ? a[(m + 1) / 2] : (a[m / 2] + a[m / 2 + 1]) / 2
            }
            for (o = 1; o <= no; o++) {
                k = order[o]; split(k, p, SUBSEP); u = p[1] SUBSEP "unloaded"
                r = (u in med) ? sprintf("%.4f", med[k] / med[u]) : "-"
                printf "| %s | %s | %d | %.4f | %.1f%% | %s |\n", p[1], p[2], n[k], med[k], 100 * med[k] / 45000, r
            }
        }' "$M/results.tsv"
}

cmd_status() {
    [ -f "$M/session.env" ] || { printf 'no session in %s\n' "$M"; return 0; }
    require_session
    printf 'MEASURE_DIR=%s\nMAIN_SHA=%s\nBASE_SHA=%s\n' "$M" "$MAIN_SHA" "$BASE_SHA"
    printf 'runs used: %s/%s\n' "$(runs_used)" "$RUN_CAP"
    if [ -f "$M/results.tsv" ]; then
        awk -F'\t' 'NR > 1 { n[$2 " " $3 " " $14]++ } END { for (k in n) print "  " k ": " n[k] }' "$M/results.tsv" | sort
    fi
    for st_file in builds.tsv probe.txt verdict.txt parallel.txt bisect.tsv bisect.result confirm.txt; do
        if [ -f "$M/$st_file" ]; then printf '%s: present\n' "$st_file"; else printf '%s: absent\n' "$st_file"; fi
    done
    if [ -f "$M/loaded.pids" ]; then
        for st_pid in $(cat "$M/loaded.pids"); do
            if pid_alive "$st_pid"; then printf 'loaded.pids: %s alive\n' "$st_pid"; else printf 'loaded.pids: %s gone\n' "$st_pid"; fi
        done
    else
        printf 'loaded.pids: absent\n'
    fi
    if [ -d "$M/.lock" ]; then printf 'lock: held by %s\n' "$(cat "$M/.lock/pid" 2>/dev/null || echo unknown)"; else printf 'lock: free\n'; fi
}

cmd_plan() {
    printf 'ROOT=%s\nMEASURE_DIR=%s (exists: %s)\n' "$ROOT" "$M" "$( [ -d "$M" ] && echo yes || echo no )"
    printf 'BASE_SHA=%s\n' "$BASE_SHA"
    if [ -f "$M/session.env" ]; then
        MAIN_SHA=$(session_get MAIN_SHA)
        printf 'MAIN_SHA=%s (recorded in session.env)\n' "$MAIN_SHA"
    elif [ -n "${MAIN_SHA_FIXED:-}" ]; then
        MAIN_SHA="$MAIN_SHA_FIXED"
        printf 'MAIN_SHA=%s (would record from MAIN_SHA_FIXED)\n' "$MAIN_SHA"
    else
        MAIN_SHA=$(git rev-parse --verify 'main^{commit}')
        printf 'MAIN_SHA would record %s\n' "$MAIN_SHA"
    fi
    if check_base_version; then printf 'version check: every MARKETING_VERSION at BASE = %s: ok\n' "$BASE_VERSION"
    else printf 'version check: FAILED\n'; fi
    if check_test_diff "$MAIN_SHA"; then printf 'test diff BASE..MAIN for %s: empty: ok\n' "$TEST_FILE"
    else printf 'test diff: NOT EMPTY (init would exit 2)\n'; fi
    pl_cands=$(compute_candidates "$MAIN_SHA")
    pl_n=$(printf '%s\n' "$pl_cands" | wc -l | tr -d ' ')
    pl_k=$(printf '%s\n' "$pl_cands" | awk -F'\t' '{ s = $4 } END { print s }')
    printf 'candidates: N=%s first-parent commits after BASE (C[0]=BASE..C[%s]=MAIN)\n' "$((pl_n - 1))" "$((pl_n - 1))"
    printf 'segments: K+1=%s (S[0]..S[%s]); bisect probes <= %s steps\n' "$((pl_k + 1))" "$pl_k" "$BISECT_MAX_STEPS"
    pl_b=$(sha8_of "$BASE_SHA"); pl_m=$(sha8_of "$MAIN_SHA")
    printf '\nCommand lines (S=%s/src-<sha8>, B=%s/build-<sha8>):\n' "$M" "$M"
    printf '  archive:   git archive --format=tar -o "%s/src-%s.tar" %s; tar -x -f ... -C "%s/src-%s"\n' "$M" "$pl_b" "$BASE_SHA" "$M" "$pl_b"
    printf '  build:     swift test -c release --package-path "%s/src-%s" --scratch-path "%s/build-%s" --filter '"'"'MeasurePreflightNoSuchTest'"'"' (log: build-<sha8>.log)\n' "$M" "$pl_b" "$M" "$pl_b"
    printf '  preflight: (same command again; log: preflight-<sha8>.log) swift test -c release --package-path "%s/src-%s" --scratch-path "%s/build-%s" --filter '"'"'MeasurePreflightNoSuchTest'"'"'\n' "$M" "$pl_b" "$M" "$pl_b"
    printf '  isolated:  swift test -c release --package-path "%s/src-%s" --scratch-path "%s/build-%s" --filter '"'"'%s'"'"'\n' "$M" "$pl_m" "$M" "$pl_m" "$TEST_FILTER"
    printf '  probe:     swift test --parallel -c release --package-path "%s/src-%s" --scratch-path "%s/build-%s" --filter '"'"'%s'"'"' [--verbose]\n' "$M" "$pl_m" "$M" "$pl_m" "$PROBE_FILTER"
    printf '  parallel:  swift test --parallel -c release --package-path "%s/src-%s" --scratch-path "%s/build-%s" --xunit-output "%s/logs/<seq>-parallel-MAIN-%s.xml" $PARALLEL_EXTRA\n' "$M" "$pl_m" "$M" "$pl_m" "$M" "$pl_m"
    printf '  busy load: yes > /dev/null & x %s (hw.ncpu), 10 s settle\n' "$(sysctl -n hw.ncpu)"
    printf '\nSchedule: init -> prepare base -> prepare main -> probe -> unloaded (B M B M B M, +<=2 pairs)\n'
    printf '          -> loaded (B M B M) -> parallel (B, M) -> verdict -> [bisect -> confirm (P C P C P C) if REAL]\n'
    printf 'Budget: cap %s slow runs; worst case 10 unloaded + 4 loaded + 2 parallel + 15 bisect + 6 confirm = 37\n' "$RUN_CAP"
}

# --- dispatch -----------------------------------------------------------------
case "$CMD" in
    plan) cmd_plan; exit 0 ;;
    status) cmd_status; exit 0 ;;
esac

trap on_exit EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

case "$CMD" in
    init)
        cmd_init ;;
    prepare)
        [ $# -eq 2 ] || die 1 "usage: prepare <base|main|full-sha>"
        start_command; cmd_prepare "$2" ;;
    probe) start_command; cmd_probe ;;
    unloaded) start_command; cmd_unloaded ;;
    loaded) start_command; cmd_loaded ;;
    parallel) start_command; cmd_parallel ;;
    verdict) start_command; cmd_verdict ;;
    bisect) start_command; cmd_bisect ;;
    confirm) start_command; cmd_confirm ;;
    table) require_session; cmd_table ;;
    baseline)
        cmd_init
        [ "$LOCK_OWNED" -eq 1 ] || take_lock
        handle_stale_pids
        reconcile_interrupted
        cmd_prepare base
        cmd_prepare main
        cmd_probe
        cmd_unloaded
        cmd_loaded
        cmd_parallel
        cmd_verdict ;;
    *) usage >&2; exit 1 ;;
esac
