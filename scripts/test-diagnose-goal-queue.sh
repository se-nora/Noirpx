#!/bin/sh
# test-diagnose-goal-queue.sh — sandbox test for diagnose-goal-queue.sh
# Creates temp Goals/ fixtures with known violations, runs diagnostic, asserts behavior.
# Exits 0 on all assertions passing; nonzero on any failure.
# Never leaves git dirt in the repo.

set -eu

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(git rev-parse --show-toplevel)"
DIAGNOSE="$SCRIPT_DIR/diagnose-goal-queue.sh"
GOALQ="$HOME/.config/opencode/skills/noirpx-loop-v2/scripts/goalq.py"

# Verify prerequisites
if [ ! -x "$DIAGNOSE" ]; then
    echo "FAIL: diagnose-goal-queue.sh not executable at $DIAGNOSE"
    exit 1
fi
if [ ! -f "$GOALQ" ]; then
    echo "FAIL: goalq not found at $GOALQ"
    exit 1
fi

TMPDIR="$(mktemp -d /tmp/goalq-test.XXXXXX)"
trap 'rm -rf "$TMPDIR"' EXIT

echo "Test directory: $TMPDIR"

# Copy current Goals/ to temp dir as baseline
cp -R "$REPO_ROOT/Goals" "$TMPDIR/Goals.clean"

# ---- Test 1: Clean tree (should pass validation, rc=0) ----
echo "=== Test 1: Clean tree ==="
if "$DIAGNOSE" --goals-dir "$TMPDIR/Goals.clean" >"$TMPDIR/out.clean" 2>&1; then
    echo "PASS: clean tree rc=0"
else
    echo "FAIL: clean tree should pass validation"
    cat "$TMPDIR/out.clean"
    exit 1
fi
if grep -q "\[VALIDATION\]" "$TMPDIR/out.clean" \
    && grep -q "\[SCHEDULER\]" "$TMPDIR/out.clean" \
    && grep -q "\[GOALS-LOG\]" "$TMPDIR/out.clean" \
    && grep -q "\[CLAIMS\]" "$TMPDIR/out.clean" \
    && grep -q "\[WORKTREES\]" "$TMPDIR/out.clean"; then
    echo "PASS: clean output has all required sections"
else
    echo "FAIL: clean output missing sections"
    cat "$TMPDIR/out.clean"
    exit 1
fi

# ---- Test 2: Dangling dependency (orphaned dep) ----
echo "=== Test 2: Dangling dependency ==="
cp -R "$TMPDIR/Goals.clean" "$TMPDIR/Goals.dangling"
# Create a Todo goal that depends on a non-existent goal
cat > "$TMPDIR/Goals.dangling/Todo/test-dangling-dep.md" <<'EOF'
---
id: test-dangling-dep
title: Test dangling dep
status: todo
priority: 99
track: test
depends: [this-goal-does-not-exist-anywhere]
blocked-by: []
areas: [test]
---
## Why
Test fixture.
## Scope
None.
## Acceptance
- Fails validation.
EOF

if ! "$DIAGNOSE" --goals-dir "$TMPDIR/Goals.dangling" >"$TMPDIR/out.dangling" 2>&1; then
    echo "FAIL: diagnostic should exit 0 always (dangling dep)"
    cat "$TMPDIR/out.dangling"
    exit 1
fi
if grep -q "unknown dependency" "$TMPDIR/out.dangling"; then
    echo "PASS: validation error mentions unknown dependency"
else
    echo "FAIL: validation error should mention unknown dependency"
    cat "$TMPDIR/out.dangling"
    exit 1
fi

# ---- Test 3: Status/folder mismatch ----
echo "=== Test 3: Status/folder mismatch ==="
cp -R "$TMPDIR/Goals.clean" "$TMPDIR/Goals.mismatch"
# Create a Merged file with status: todo (wrong)
mkdir -p "$TMPDIR/Goals.mismatch/Merged"
cat > "$TMPDIR/Goals.mismatch/Merged/0.99.0.test-mismatch.md" <<'EOF'
---
id: test-mismatch
title: Test mismatch
status: todo
priority: 99
track: test
depends: []
blocked-by: []
areas: [test]
merged-version: 0.99.0
---
## Why
Test fixture.
## Scope
None.
## Acceptance
- Fails validation.
## Result
Merged.
EOF

if ! "$DIAGNOSE" --goals-dir "$TMPDIR/Goals.mismatch" >"$TMPDIR/out.mismatch" 2>&1; then
    echo "FAIL: diagnostic should exit 0 always (status/folder mismatch)"
    cat "$TMPDIR/out.mismatch"
    exit 1
fi
if grep -q "does not match folder" "$TMPDIR/out.mismatch"; then
    echo "PASS: validation error mentions status/folder mismatch"
else
    echo "FAIL: validation error should mention status/folder mismatch"
    cat "$TMPDIR/out.mismatch"
    exit 1
fi

# ---- Test 4: Duplicate id ----
echo "=== Test 4: Duplicate id ==="
cp -R "$TMPDIR/Goals.clean" "$TMPDIR/Goals.dup"
# Create two files with same id
cat > "$TMPDIR/Goals.dup/Todo/test-dup-a.md" <<'EOF'
---
id: test-duplicate
title: Test dup A
status: todo
priority: 99
track: test
depends: []
blocked-by: []
areas: [test]
---
## Why
Test fixture.
## Scope
None.
## Acceptance
- Fails validation.
EOF

cat > "$TMPDIR/Goals.dup/Planning/test-dup-b.md" <<'EOF'
---
id: test-duplicate
title: Test dup B
status: planning
priority: 99
track: test
depends: []
blocked-by: []
areas: [test]
---
## Why
Test fixture.
## Scope
None.
## Acceptance
- Fails validation.
EOF

if ! "$DIAGNOSE" --goals-dir "$TMPDIR/Goals.dup" >"$TMPDIR/out.dup" 2>&1; then
    echo "FAIL: diagnostic should exit 0 always (duplicate id)"
    cat "$TMPDIR/out.dup"
    exit 1
fi
if grep -q "duplicate id" "$TMPDIR/out.dup"; then
    echo "PASS: validation error mentions duplicate id"
else
    echo "FAIL: validation error should mention duplicate id"
    cat "$TMPDIR/out.dup"
    exit 1
fi

# ---- Test 5: Dependency cycle ----
echo "=== Test 5: Dependency cycle ==="
cp -R "$TMPDIR/Goals.clean" "$TMPDIR/Goals.cycle"
cat > "$TMPDIR/Goals.cycle/Todo/test-cycle-a.md" <<'EOF'
---
id: test-cycle-a
title: Test cycle A
status: todo
priority: 99
track: test
depends: [test-cycle-b]
blocked-by: []
areas: [test]
---
## Why
Test fixture.
## Scope
None.
## Acceptance
- Fails validation.
EOF

cat > "$TMPDIR/Goals.cycle/Todo/test-cycle-b.md" <<'EOF'
---
id: test-cycle-b
title: Test cycle B
status: todo
priority: 99
track: test
depends: [test-cycle-a]
blocked-by: []
areas: [test]
---
## Why
Test fixture.
## Scope
None.
## Acceptance
- Fails validation.
EOF

if ! "$DIAGNOSE" --goals-dir "$TMPDIR/Goals.cycle" >"$TMPDIR/out.cycle" 2>&1; then
    echo "FAIL: diagnostic should exit 0 always (dependency cycle)"
    cat "$TMPDIR/out.cycle"
    exit 1
fi
if grep -q "dependency cycle" "$TMPDIR/out.cycle"; then
    echo "PASS: validation error mentions dependency cycle"
else
    echo "FAIL: validation error should mention dependency cycle"
    cat "$TMPDIR/out.cycle"
    exit 1
fi

# ---- Test 6: Malformed frontmatter ----
echo "=== Test 6: Malformed frontmatter ==="
cp -R "$TMPDIR/Goals.clean" "$TMPDIR/Goals.malformed"
cat > "$TMPDIR/Goals.malformed/Todo/test-malformed.md" <<'EOF'
---
id: test-malformed
title: Test malformed
status: todo
priority: 99
track: test
depends: []
blocked-by: []
areas: [test]
## Why
Test fixture.
## Scope
None.
## Acceptance
- Fails validation: unterminated frontmatter (no closing ---).
EOF

if ! "$DIAGNOSE" --goals-dir "$TMPDIR/Goals.malformed" >"$TMPDIR/out.malformed" 2>&1; then
    echo "FAIL: diagnostic should exit 0 always (malformed frontmatter)"
    cat "$TMPDIR/out.malformed"
    exit 1
fi
if grep -q "frontmatter" "$TMPDIR/out.malformed"; then
    echo "PASS: validation error mentions frontmatter"
else
    echo "FAIL: validation error should mention frontmatter"
    cat "$TMPDIR/out.malformed"
    exit 1
fi

# ---- Test 7: Empty goal file ----
echo "=== Test 7: Empty goal file ==="
cp -R "$TMPDIR/Goals.clean" "$TMPDIR/Goals.empty"
cat > "$TMPDIR/Goals.empty/Todo/test-empty.md" <<'EOF'
EOF

if ! "$DIAGNOSE" --goals-dir "$TMPDIR/Goals.empty" >"$TMPDIR/out.empty" 2>&1; then
    echo "FAIL: diagnostic should exit 0 always (empty goal file)"
    cat "$TMPDIR/out.empty"
    exit 1
fi
if grep -q -E "(empty|no frontmatter|missing frontmatter|parse)" "$TMPDIR/out.empty"; then
    echo "PASS: validation error mentions empty/missing frontmatter"
else
    echo "FAIL: validation error should mention empty/missing frontmatter"
    cat "$TMPDIR/out.empty"
    exit 1
fi

# ---- Test 8: goalq unavailable (SKIP) ----
echo "=== Test 8: goalq unavailable (SKIP) ==="
if NOIRPX_GOALQ="/nonexistent/goalq" "$DIAGNOSE" --goals-dir "$TMPDIR/Goals.clean" >"$TMPDIR/out.skip" 2>&1; then
    if grep -q "SKIP: goalq not available" "$TMPDIR/out.skip"; then
        echo "PASS: SKIPs cleanly when goalq unavailable"
    else
        echo "FAIL: should print SKIP message"
        cat "$TMPDIR/out.skip"
        exit 1
    fi
else
    echo "FAIL: SKIP path should exit 0"
    cat "$TMPDIR/out.skip"
    exit 1
fi

# ---- Test 9: No mutation (git status clean) ----
echo "=== Test 9: No mutation ==="
# Run diagnostic on a fixture, then check git status in that fixture (should be clean)
cd "$TMPDIR/Goals.clean"
git init -q
git config user.email "test@test"
git config user.name "Test"
git add -A
git commit -q -m "baseline"
"$DIAGNOSE" --goals-dir "$TMPDIR/Goals.clean" >/dev/null 2>&1 || true
if [ -z "$(git status --porcelain)" ]; then
    echo "PASS: diagnostic does not mutate worktree"
else
    echo "FAIL: diagnostic mutated worktree"
    git status --short
    exit 1
fi

echo ""
echo "=== ALL TESTS PASSED ==="
exit 0