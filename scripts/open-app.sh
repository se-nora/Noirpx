#!/bin/bash
# Launch a built Noirpx.app, but refuse first if a framework the binary links
# is missing from the bundle. A half-built or stale Debug app (SwiftPM targets
# are separate frameworks there) otherwise dies at launch with the macOS dialog
# "Noirpx cannot be opened because of a problem" (dyld: Library not loaded).
#
# Usage: scripts/open-app.sh <path/to/Noirpx.app> [app arguments...]
#        scripts/open-app.sh --check <path/to/Noirpx.app>   (check only)
set -euo pipefail

check_only=0
if [[ "${1:-}" == "--check" ]]; then check_only=1; shift; fi
app="${1:-}"
if [[ -z "$app" ]]; then echo "usage: $0 [--check] <Noirpx.app> [args...]" >&2; exit 2; fi
shift || true

binary="$app/Contents/MacOS/Noirpx"
if [[ ! -x "$binary" ]]; then
  echo "open-app: no executable at $binary (build the app first)" >&2
  exit 1
fi

missing=0
while IFS= read -r framework; do
  name="${framework%%.framework*}"
  name="${name##*/}"
  if [[ ! -e "$app/Contents/Frameworks/$name.framework" ]]; then
    echo "open-app: $name.framework is linked but not in $app/Contents/Frameworks" >&2
    missing=1
  fi
done < <(otool -L "$binary" | awk '/@rpath\/.*\.framework/ {print $1}')

if (( missing )); then
  echo "open-app: refusing to launch; rebuild this app (xcodebuild ... build) and retry" >&2
  exit 1
fi
(( check_only )) && { echo "open-app: $app OK"; exit 0; }

if (( $# )); then exec open -n "$app" --args "$@"; fi
exec open -n "$app"
