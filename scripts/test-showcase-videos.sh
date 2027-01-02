#!/bin/sh
# Self-test for scripts/showcase-videos.sh: runs it against a throwaway git
# repository and checks that every rejected argument exits 2 before anything
# is written (unknown base ref, a directory that is not a git worktree, a
# missing worktree, a bad SHOWCASE_VIDEO_CAP, a base with no shared history,
# an out-dir that is a file), that a range without scenario changes exits 0
# silently without calling swift, and that a render whose ffmpeg exits 1 fails
# with the scenario id and ffmpeg's status, prints no TSV line, and leaves no
# video, partial file, log, or ffmpeg process behind. It also checks that a
# modified fingerprint selects its scenario as `state-changed`, that an added
# one selects nothing, and that an unknown fingerprint id is an error. With
# SHOWCASE_CAPTURE_COMPARISON set, it checks that a render never calls swift,
# that a value that is not an absolute path to an executable file is rejected
# like a bad argument, and that an empty value still builds.
#
# usage: sh scripts/test-showcase-videos.sh [<CaptureComparison>]
# Run it with sh; the file is not marked executable.
#
# <CaptureComparison> defaults to .build/release/CaptureComparison; this test
# does not build it. `swift` and `ffmpeg` are stubs put first on PATH, so the
# real toolchain and encoder never run.
set -eu

root="$(cd "$(dirname "$0")/.." && pwd -P)"
script="$root/scripts/showcase-videos.sh"
bin_arg="${1:-$root/.build/release/CaptureComparison}"
case "$bin_arg" in
  /*) bin="$bin_arg" ;;
  *) bin="$PWD/$bin_arg" ;;
esac
if [ ! -f "$bin" ] || [ ! -x "$bin" ]; then
  echo "error: CaptureComparison executable not found: $bin" >&2
  echo "build it first: swift build -c release --product CaptureComparison --scratch-path .build" >&2
  exit 1
fi

work="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/showcase-videos-selftest.XXXXXX")" && pwd -P)"
watchdog=""

kill_ffmpegs() {
  [ -f "$work/ffmpeg-pids" ] || return 0
  while read -r pid; do kill -9 "$pid" 2>/dev/null || true; done < "$work/ffmpeg-pids"
}

kill_tree() {
  for child_pid in $(pgrep -P "$1" 2>/dev/null || true); do kill_tree "$child_pid"; done
  kill -9 "$1" 2>/dev/null || true
}

cleanup() {
  kill_ffmpegs
  [ -z "$watchdog" ] || kill "$watchdog" 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=selftest GIT_AUTHOR_EMAIL=selftest@example.invalid
export GIT_COMMITTER_NAME=selftest GIT_COMMITTER_EMAIL=selftest@example.invalid

repo="$work/repo"
fgit() { git -C "$repo" -c commit.gpgsign=false -c core.hooksPath=/dev/null -c init.defaultBranch=main "$@"; }

# Fixture: a placeholder commit ($base0), then one commit adding a file for
# every catalog scenario's source, plus an orphan commit with no shared history.
mkdir -p "$repo"
fgit init -q
echo placeholder > "$repo/README"
fgit add README
fgit commit -q -m placeholder
base0="$(fgit rev-parse HEAD)"
"$bin" --list-scenarios > "$work/list"
first_id="$(head -n 1 "$work/list" | cut -f1)"
[ -n "$first_id" ] || { echo "error: $bin --list-scenarios printed no scenario" >&2; exit 1; }
mkdir -p "$repo/Sources/SandboxScenarios/Scenarios"
cut -f3 "$work/list" | sed 's#.*/##' > "$work/names"
while read -r name; do
  echo "// $name" > "$repo/Sources/SandboxScenarios/Scenarios/$name"
done < "$work/names"
fgit add Sources
fgit commit -q -m scenarios
orphan="$(fgit commit-tree "$(fgit mktree < /dev/null)" -m orphan)"
scenarios="$(fgit rev-parse HEAD)"

# Commits adding a fingerprint for the first scenario, then moving it, then
# adding and moving a fingerprint no scenario has.
mkdir -p "$repo/Tests/ScenarioFingerprints"
commit_fingerprint() {
  echo "$2" > "$repo/Tests/ScenarioFingerprints/$1.txt"
  fgit add Tests
  fgit commit -q -m "fingerprint $1 $2"
  fgit rev-parse HEAD
}
added="$(commit_fingerprint "$first_id" 1111111111111111)"
moved="$(commit_fingerprint "$first_id" 2222222222222222)"
stray_added="$(commit_fingerprint no-such-scenario 1111111111111111)"
stray_moved="$(commit_fingerprint no-such-scenario 2222222222222222)"
# From $moved: one commit changing the first scenario's source and fingerprint.
fgit checkout -q "$moved"
echo "// edited" >> "$repo/Sources/SandboxScenarios/Scenarios/$(head -n 1 "$work/names")"
fgit add Sources
both="$(commit_fingerprint "$first_id" 3333333333333333)"
fgit checkout -q "$scenarios"

# swift stub: records its arguments; `--show-bin-path` prints a directory whose
# CaptureComparison is the binary under test.
mkdir -p "$work/swiftbin" "$work/fakebin" "$work/ffbin"
cat > "$work/swiftbin/swift" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> '$work/swift-calls'
for arg in "\$@"; do
  if [ "\$arg" = --show-bin-path ]; then printf '%s\n' '$work/fakebin'; exit 0; fi
done
[ "\$1" = build ] || exit 97
exit 0
EOF
ln -s "$bin" "$work/fakebin/CaptureComparison"

# ffmpeg stub: records its pid and its parent's, creates the output it was
# given (the partial file), and exits 1 without reading its input.
cat > "$work/ffbin/ffmpeg" <<EOF
#!/bin/sh
echo "\$\$" >> '$work/ffmpeg-pids'
echo "\$PPID" > '$work/ffmpeg-ppid'
for last in "\$@"; do :; done
: > "\$last"
echo "stub ffmpeg: exit 1" >&2
exit 1
EOF
chmod 755 "$work/swiftbin/swift" "$work/ffbin/ffmpeg"

failures=0

# run_case <name> [VAR=value...] -- <showcase-videos args>: runs the script with
# a 60 s watchdog; stdout and stderr go to $work/<name>.out and .err.
run_case() {
  name="$1"; shift
  count=$#
  for arg in "$@"; do
    if [ "$arg" = -- ]; then set -- "$@" sh "$script"; else set -- "$@" "$arg"; fi
  done
  shift "$count"
  env -u NOIRPX_FFMPEG -u SHOWCASE_VIDEO_CAP -u SHOWCASE_CAPTURE_COMPARISON "$@" > "$work/$name.out" 2> "$work/$name.err" &
  child=$!
  (
    i=0
    while [ "$i" -lt 60 ]; do sleep 1; i=$((i + 1)); done
    : > "$work/timeout-$name"
    kill_ffmpegs
    kill_tree "$child"
  ) &
  watchdog=$!
  rc=0
  wait "$child" || rc=$?
  kill "$watchdog" 2>/dev/null || true
  wait "$watchdog" 2>/dev/null || true
  watchdog=""
  problems=""
  [ ! -e "$work/timeout-$name" ] || problems="timed out after 60 s"
}

problem() { problems="${problems:+$problems; }$1"; }
expect_rc() { [ "$rc" -eq "$1" ] || problem "exit $rc, expected $1"; }
expect_err() { grep -Fq -- "$1" "$work/$name.err" || problem "stderr lacks '$1'"; }
expect_err_lacks() { ! grep -Fq -- "$1" "$work/$name.err" || problem "stderr has '$1'"; }
expect_no_stdout() { [ ! -s "$work/$name.out" ] || problem "stdout is not empty"; }
expect_no_stderr() { [ ! -s "$work/$name.err" ] || problem "stderr is not empty"; }
expect_absent() { [ ! -e "$1" ] && [ ! -L "$1" ] || problem "$1 exists"; }
expect_empty_dir() {
  if [ ! -d "$1" ]; then problem "$1 is not a directory"
  elif [ -n "$(ls -A "$1")" ]; then problem "$1 is not empty: $(ls -A "$1" | tr '\n' ' ')"
  fi
}

report() {
  if [ -z "$problems" ]; then
    echo "ok $name"
  else
    echo "FAIL $name: $problems"
    sed 's/^/    stderr: /' "$work/$name.err"
    failures=$((failures + 1))
  fi
}

run_case no-such-ref -- "$repo" no-such-ref "$work/c1/out"
expect_rc 2; expect_err "unknown base ref"; expect_absent "$work/c1"
report

mkdir "$work/plain"
run_case not-a-git-worktree GIT_CEILING_DIRECTORIES="$work" -- "$work/plain" HEAD "$work/c2/out"
expect_rc 2; expect_err "not a git worktree"; expect_err_lacks "fatal:"; expect_absent "$work/c2"
report

run_case missing-worktree -- "$work/no-such-worktree" HEAD "$work/c3/out"
expect_rc 2; expect_absent "$work/c3"
report

run_case bad-cap-zero SHOWCASE_VIDEO_CAP=0 -- "$repo" HEAD "$work/c4/out"
expect_rc 2; expect_absent "$work/c4"
report

run_case bad-cap-text SHOWCASE_VIDEO_CAP=abc -- "$repo" HEAD "$work/c5/out"
expect_rc 2; expect_absent "$work/c5"
report

run_case unrelated-base -- "$repo" "$orphan" "$work/c6/out"
expect_rc 2; expect_err "shares no history"; expect_absent "$work/c6"
report

printf 'keep\n' > "$work/c7-file"
cp "$work/c7-file" "$work/c7-copy"
run_case out-dir-is-file -- "$repo" HEAD "$work/c7-file"
expect_rc 2; expect_err "not a directory"
cmp -s "$work/c7-file" "$work/c7-copy" || problem "$work/c7-file changed"
report

run_case no-change-range PATH="$work/swiftbin:$PATH" -- "$repo" HEAD "$work/c8/out"
expect_rc 0; expect_no_stdout; expect_no_stderr; expect_empty_dir "$work/c8/out"
expect_absent "$work/swift-calls"
report

run_case render-failure SHOWCASE_VIDEO_CAP=3 PATH="$work/ffbin:$work/swiftbin:$PATH" -- "$repo" "$base0" "$work/c9/out"
expect_rc 1
printf '%s\n' "build -c release --product CaptureComparison --scratch-path .build" \
  "build -c release --product CaptureComparison --scratch-path .build --show-bin-path" > "$work/swift-calls-expected"
cmp -s "$work/swift-calls" "$work/swift-calls-expected" || problem "swift calls differ: $(cat "$work/swift-calls" 2>/dev/null | tr '\n' '|')"
expect_err "error: render failed for $first_id: Error: ffmpeg failed (status 1)"
expect_no_stdout; expect_empty_dir "$work/c9/out"
if [ -s "$work/ffmpeg-ppid" ]; then
  capture_pid="$(cat "$work/ffmpeg-ppid")"
  for dir in "${TMPDIR:-/tmp}" "$(getconf DARWIN_USER_TEMP_DIR)"; do
    for log in "${dir%/}"/CaptureComparison-ffmpeg-"$capture_pid"-*; do
      [ ! -e "$log" ] || problem "ffmpeg log left behind: $log"
    done
  done
else
  problem "the ffmpeg stub never ran"
fi
if [ -f "$work/ffmpeg-pids" ]; then
  while read -r pid; do
    ! kill -0 "$pid" 2>/dev/null || problem "ffmpeg stub $pid still running"
  done < "$work/ffmpeg-pids"
fi
report

# ffmpeg stub that succeeds, for the selection cases.
mkdir -p "$work/okbin"
cat > "$work/okbin/ffmpeg" <<'EOF'
#!/bin/sh
for last in "$@"; do :; done
cat > /dev/null
echo video > "$last"
EOF
chmod 755 "$work/okbin/ffmpeg"

fgit checkout -q "$added"
run_case added-fingerprint-only PATH="$work/swiftbin:$PATH" -- "$repo" "$scenarios" "$work/c10/out"
expect_rc 0; expect_no_stdout
report

fgit checkout -q "$moved"
run_case moved-fingerprint PATH="$work/okbin:$work/swiftbin:$PATH" -- "$repo" "$added" "$work/c11/out"
expect_rc 0
[ "$(cut -f1,4 "$work/moved-fingerprint.out")" = "$first_id$(printf '\t')state-changed" ] \
  || problem "unexpected stdout: $(cat "$work/moved-fingerprint.out")"
report

fgit checkout -q "$both"
run_case source-and-fingerprint PATH="$work/okbin:$work/swiftbin:$PATH" -- "$repo" "$moved" "$work/c13/out"
expect_rc 0
[ "$(cut -f1,4 "$work/source-and-fingerprint.out")" = "$first_id$(printf '\t')state-changed" ] \
  || problem "unexpected stdout: $(cat "$work/source-and-fingerprint.out")"
report

fgit checkout -q "$stray_moved"
run_case unknown-fingerprint PATH="$work/okbin:$work/swiftbin:$PATH" -- "$repo" "$stray_added" "$work/c12/out"
expect_rc 1; expect_err "belongs to no catalog scenario"; expect_no_stdout
report

# A prebuilt CaptureComparison: a swift stub that records its call and fails
# proves that nothing is built. The binary's path holds a space.
mkdir -p "$work/noswiftbin" "$work/pre built"
cat > "$work/noswiftbin/swift" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> '$work/forbidden-swift-calls'
exit 97
EOF
chmod 755 "$work/noswiftbin/swift"
ln -s "$bin" "$work/pre built/CaptureComparison"
tab="$(printf '\t')"

fgit checkout -q "$moved"
run_case prebuilt-render SHOWCASE_CAPTURE_COMPARISON="$work/pre built/CaptureComparison" \
  PATH="$work/okbin:$work/noswiftbin:$PATH" -- "$repo" "$added" "$work/c14/out"
expect_rc 0
[ "$(cut -f1,3,4 "$work/prebuilt-render.out")" = "$first_id$tab$work/c14/out/$first_id.mp4${tab}state-changed" ] \
  || problem "unexpected stdout: $(cat "$work/prebuilt-render.out")"
[ -s "$work/c14/out/$first_id.mp4" ] || problem "no video rendered"
expect_absent "$work/forbidden-swift-calls"
report

rm -f "$work/swift-calls"
run_case empty-prebuilt-builds SHOWCASE_CAPTURE_COMPARISON= PATH="$work/okbin:$work/swiftbin:$PATH" \
  -- "$repo" "$added" "$work/c15/out"
expect_rc 0
cmp -s "$work/swift-calls" "$work/swift-calls-expected" || problem "swift calls differ: $(cat "$work/swift-calls" 2>/dev/null | tr '\n' '|')"
report

# reject_prebuilt <name> <value> <base-ref> <out-parent>: the value is a bad
# argument, reported in one line before anything is written or built.
reject_prebuilt() {
  run_case "$1" SHOWCASE_CAPTURE_COMPARISON="$2" PATH="$work/okbin:$work/noswiftbin:$PATH" \
    -- "$repo" "$3" "$4/out"
  expect_rc 2; expect_no_stdout; expect_absent "$4"
  expect_err "error: SHOWCASE_CAPTURE_COMPARISON is not an absolute path to an executable file: $2"
  [ "$(wc -l < "$work/$name.err")" -eq 1 ] || problem "stderr is not one line"
  expect_absent "$work/forbidden-swift-calls"
  report
}

# HEAD as the base selects nothing: the value is checked all the same.
reject_prebuilt prebuilt-missing "$work/no-such-binary" HEAD "$work/c16"
printf '#!/bin/sh\n' > "$work/not-executable"
chmod 644 "$work/not-executable"
reject_prebuilt prebuilt-not-executable "$work/not-executable" "$added" "$work/c17"
reject_prebuilt prebuilt-directory "$work/pre built" "$added" "$work/c18"
# The relative path names an executable from where the script is called.
cd "$work"
[ -x "pre built/CaptureComparison" ] || { echo "error: fixture binary missing" >&2; exit 1; }
reject_prebuilt prebuilt-relative "pre built/CaptureComparison" "$added" "$work/c19"
cd "$root"

if [ "$failures" -ne 0 ]; then
  echo "$failures showcase-videos self-test(s) failed"
  exit 1
fi
echo "all showcase-videos self-tests passed"
