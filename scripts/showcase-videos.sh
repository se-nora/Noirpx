#!/bin/sh
# Render the showcase scenarios a change touched or whose end state it moved.
#
# usage: scripts/showcase-videos.sh <worktree> <base-ref> <out-dir>
#
# Between merge-base(<base-ref>, HEAD) and HEAD, selects the catalog scenarios
# whose file under Sources/SandboxScenarios/Scenarios/ was added or modified
# (mapped through `CaptureComparison --list-scenarios`, third field: the
# scenario's source file) and those whose end-state fingerprint
# Tests/ScenarioFingerprints/<id>.txt was modified, and renders them with the
# current checkout's build to <out-dir>/<id>.mp4, in catalog order. A
# fingerprint that was only added selects nothing: there is no earlier state.
#
# stdout: one line per video, `id<TAB>title<TAB>absolute-path<TAB>kind`,
# printed only after every render succeeded; kind is `state-changed` (the
# fingerprint moved, so the caller should compare with the base version) or
# `source`. Nothing selected: exit 0, empty stdout, no build. At most
# SHOWCASE_VIDEO_CAP videos (default 3, integer >= 1); the ids over the cap are
# named on stderr. Build and render output goes to stderr.
#
# With SHOWCASE_CAPTURE_COMPARISON set and not empty, that file is used as
# CaptureComparison and `swift` is not run. The caller answers for the binary
# matching the checkout; this script cannot check it. Otherwise the product is
# built in <worktree>/.build.
#
# Exit status: 0 success; 1 build, listing, mapping, or render failure; 2 bad
# arguments: wrong argument count, bad SHOWCASE_VIDEO_CAP, a
# SHOWCASE_CAPTURE_COMPARISON that is not an absolute path to an executable
# file, missing worktree, a directory that is not a git worktree, unknown base
# ref, a base with no history shared with HEAD, an out-dir that exists and is
# not a directory or cannot be created. Every argument is checked before
# anything is written, so a rejected call creates no out-dir. Never checks out,
# stashes, or resets: an uncommitted change is rendered as it is, with a
# warning. The renders inherit the environment, so NOIRPX_FFMPEG chooses their
# ffmpeg (see README.md).
set -eu

[ "$#" -eq 3 ] || { echo "usage: $0 <worktree> <base-ref> <out-dir>" >&2; exit 2; }
wt="$1"
base="$2"
out="$3"
cap="${SHOWCASE_VIDEO_CAP:-3}"
case "$cap" in
  ''|*[!0-9]*) echo "error: SHOWCASE_VIDEO_CAP must be an integer >= 1, got '$cap'" >&2; exit 2 ;;
esac
[ "$cap" -ge 1 ] || { echo "error: SHOWCASE_VIDEO_CAP must be an integer >= 1, got '$cap'" >&2; exit 2; }
[ -d "$wt" ] || { echo "error: worktree not found: $wt" >&2; exit 2; }
inside="$(git -C "$wt" rev-parse --is-inside-work-tree 2>/dev/null)" || inside=""
[ "$inside" = true ] || { echo "error: not a git worktree: $wt" >&2; exit 2; }
git -C "$wt" rev-parse --verify --quiet "$base^{commit}" >/dev/null 2>&1 || { echo "error: unknown base ref: $base" >&2; exit 2; }
merge_base="$(git -C "$wt" merge-base "$base" HEAD 2>/dev/null)" || { echo "error: $base shares no history with HEAD" >&2; exit 2; }
if { [ -e "$out" ] || [ -L "$out" ]; } && [ ! -d "$out" ]; then
  echo "error: out-dir exists and is not a directory: $out" >&2
  exit 2
fi
prebuilt="${SHOWCASE_CAPTURE_COMPARISON:-}"
if [ -n "$prebuilt" ]; then
  case "$prebuilt" in
    /*) [ -f "$prebuilt" ] && [ -x "$prebuilt" ] ;;
    *) false ;;
  esac || { echo "error: SHOWCASE_CAPTURE_COMPARISON is not an absolute path to an executable file: $prebuilt" >&2; exit 2; }
fi

mkdir -p "$out" || { echo "error: cannot create out-dir: $out" >&2; exit 2; }
out_abs="$(cd "$out" && pwd)"
cd "$wt"

changed="$(git diff --name-only --no-renames --diff-filter=AM "$merge_base" HEAD -- Sources/SandboxScenarios/Scenarios/)"
moved="$(git diff --name-only --no-renames --diff-filter=M "$merge_base" HEAD -- Tests/ScenarioFingerprints/ \
  | sed -n 's#^Tests/ScenarioFingerprints/\(.*\)\.txt$#\1#p')"
[ -n "$changed$moved" ] || exit 0

if [ -n "$(git status --porcelain)" ]; then
  echo "showcase-videos: warning: the worktree has uncommitted changes; rendering the working tree, not HEAD" >&2
fi

if [ -n "$prebuilt" ]; then
  capture="$prebuilt"
else
  if ! swift build -c release --product CaptureComparison --scratch-path .build 1>&2; then
    echo "error: swift build of CaptureComparison failed" >&2
    exit 1
  fi
  bin_dir="$(swift build -c release --product CaptureComparison --scratch-path .build --show-bin-path)" || {
    echo "error: cannot locate the CaptureComparison build" >&2
    exit 1
  }
  capture="$bin_dir/CaptureComparison"
fi
list="$("$capture" --list-scenarios)" || { echo "error: CaptureComparison --list-scenarios failed" >&2; exit 1; }

tab="$(printf '\t')"
source_names="$(printf '%s\n' "$list" | cut -f3 | sed 's#.*/##')"
changed_names=""
for file in $changed; do
  name="${file##*/}"
  if ! printf '%s\n' "$source_names" | grep -Fqx "$name"; then
    echo "error: $file declares no catalog scenario (add it to SandboxCatalog.all)" >&2
    exit 1
  fi
  changed_names="$changed_names$name
"
done

for id in $moved; do
  if ! printf '%s\n' "$list" | cut -f1 | grep -Fqx "$id"; then
    echo "error: Tests/ScenarioFingerprints/$id.txt belongs to no catalog scenario" >&2
    exit 1
  fi
done

selected=""
skipped=""
count=0
while IFS="$tab" read -r id title source; do
  [ -n "$id" ] || continue
  if printf '%s\n' "$moved" | grep -Fqx "$id"; then
    kind=state-changed
  elif printf '%s' "$changed_names" | grep -Fqx "${source##*/}"; then
    kind=source
  else
    continue
  fi
  if [ "$count" -lt "$cap" ]; then
    selected="$selected$id$tab$title$tab$kind
"
    count=$((count + 1))
  else
    skipped="$skipped $id"
  fi
done <<EOF
$list
EOF

[ -z "$skipped" ] || echo "showcase-videos: skipped (cap $cap):$skipped" >&2

results=""
while IFS="$tab" read -r id title kind; do
  [ -n "$id" ] || continue
  path="$out_abs/$id.mp4"
  if ! reason="$("$capture" --scenario "$id" --out "$path" 2>&1)"; then
    echo "error: render failed for $id: $reason" >&2
    exit 1
  fi
  [ -z "$reason" ] || printf '%s\n' "$reason" >&2
  results="$results$id$tab$title$tab$path$tab$kind
"
done <<EOF
$selected
EOF

printf '%s' "$results"
