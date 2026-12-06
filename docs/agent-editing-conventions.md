# Agent Editing Conventions

Runbook for stable `read`/`write`/`edit`/`glob`/`grep` calls inside Noirpx goal
passes. Follow the pre-flight checklist below on every file edit. The mandatory
rules are in the global `~/.config/opencode/AGENTS.md` (section "File
editing"), which every opencode and Claude Code session loads; the repository
`AGENTS.md` (section "File Editing Conventions (mandatory for all passes)") adds
the Noirpx goal-pass rules. This runbook expands both with annotated examples
drawn from the observed pass-tool failure evidence.

## Pre-flight checklist

### 1. PRE-READ the target file

Before any `edit` or `write`, read the target file (or its parent directory for
`glob`) to get current content. Never assume content matches the spec, the goal
brief, or a previous read. File layouts change between goals (for example,
`Sources/SimulationCore/MaterialBrush.swift` moved to `Material.swift` under
`simcore-file-layout`; reading the stale flat path produces "File not found").

If the file might not exist, `glob`/`read` the parent directory first to confirm
the current path.

### 2. `write`: ALWAYS include `path`

`path` is required; `content` alone is invalid. The path must be absolute or
relative to the current worktree root. Goal passes run in
`/Users/nora/Noirpx-worktrees/<goal-id>/` — never write to
`integration-main/...` or `~/.config/opencode/skills/noirpx-loop-v2/state/...` from a goal pass.

Bad:
```
{ "content": "# status" }          # missing `path`
```

Good:
```
{ "path": "/Users/nora/Noirpx-worktrees/fix-goal-pass-edit-failures/AGENTS.md", "content": "# ..." }
```

### 3. `edit`: oldString must be EXACT and UNIQUE

Copy oldString directly from the pre-read output, preserving exact whitespace,
indentation, and line endings. oldString must match exactly ONE occurrence.

- If it matches multiple times, extend the surrounding context or use
  `replaceAll: true`.
- Verify newString is NOT already present in the file before editing (search
  pre-read output).
- If oldString == newString, the edit is a no-op — do not call edit.

### 4. After a failed edit: RE-READ before retrying

The file may have changed (edit partially applied, concurrent change, or the
error was "already applied"). Do not retry with the same oldString without a
fresh `read`.

## Annotated examples from failure evidence

| Failure signature | Cause | Fix |
|---|---|---|
| `write :: Missing key: path` (18× hud-material-discovery) | `write` called with only `content`, no `path`. | Always supply `path`. |
| `read :: File not found: MaterialBrush.swift` (hud-material-discovery) | Targeted stale flat path; file is now `Material.swift`. | Pre-read parent dir to confirm current path. |
| `edit :: Could not find oldString` (explosions, checks-warm-builds, sim-benchmark-harness) | oldString copied from spec/brief with different line wrapping or indentation than the file. | Copy oldString verbatim from pre-read output. |
| `edit :: newString already in the file` (hud-material-discovery, creatures, etc.) | Same edit retried after it already applied; no re-read between attempts. | Search pre-read output for newString before editing; skip if present. |
| `edit :: No changes to apply: oldString and newString are identical` (host-split, test-suite-speed, etc.) | Edit constructed with identical oldString/newString. | Skip the edit; no diff intended. |
| `edit :: Found N matches for oldString` (process-log 4×, CaveWorldGenTests 5×) | oldString too short/generic; tool requires uniqueness or `replaceAll`. | Extend context or set `replaceAll: true`. |
| `edit/read :: targeting integration-main/... or state/...` (sim-benchmark-harness, wand-stats, etc.) | Implementer confused goal worktree with integration-main or state paths. | Target `/Users/nora/Noirpx-worktrees/<goal-id>/`; use relative paths from worktree root. |

## Constructing Exact-Match oldStrings for the Edit Tool

The edit tool requires byte-exact `oldString` matches including all whitespace,
indentation, line endings, and comment wrapping. The most common failure is
copying `oldString` from a spec, brief, or memory instead of from a fresh
pre-read of the target file.

### Rule

**Before every `edit`, pre-read the target file and copy `oldString` verbatim
from that fresh read output.** Do not construct it from the spec, the goal
brief, or a previous read.

### Annotated Failure: SaveCodec.swift Comment Indentation (rigid-bodies pass)

**File:** `Sources/SimulationCore/Persistence/SaveCodec.swift` (current main lines 7–9)

```
    /// Cave Run format version (v2). Distinct from v1 so old and new saves are
    /// never misread as one another.
    public static let v2FormatVersion: UInt16 = 2
```

**Model's oldString (failed):**
```
/// Cave Run format version (v2). Distinct from v1 so old and new saves are
/// never misread as one another.
    public static let v2FormatVersion: UInt16 = 3
```

**Difference:** The two `///` comment lines are missing their 4-space leading
indentation in the model's `oldString`. The file has 4 spaces before each `///`;
the model's string started at column 0. The edit tool rejected it with
`Could not find oldString`.

**Why this happens:** The model read the file earlier in the pass (or copied
from a spec where the comment block was shown without the surrounding
indentation), then constructed `oldString` from memory without a fresh pre-read.

### Pre-edit Checklist

1. **Pre-read** the target file immediately before the edit.
2. **Copy** the exact block you want to replace from the pre-read output
   (including all leading/trailing whitespace, indentation, line endings).
3. **Verify uniqueness** — search the pre-read output for the block; if it
   matches multiple times, extend context or use `replaceAll: true`.
4. **Verify `newString` is absent** — search the pre-read output for
   `newString`; if already present, skip the edit (no-op is forbidden).
5. **Do not retry** with the same `oldString` after a failure; re-read first.

### Common Whitespace Pitfalls

| Pitfall | Example | Fix |
|---|---|---|
| Missing indentation on comment lines | `/// comment` vs `    /// comment` | Copy from pre-read; check column alignment. |
| Trailing spaces | `let x = 1 ` vs `let x = 1` | Pre-read captures exact bytes; do not trim. |
| Mixed tabs/spaces | File uses spaces; model copies tabs from spec | Never copy from spec; copy from file. |
| Line endings (LF vs CRLF) | Rare on macOS; possible in generated files | Pre-read captures actual line endings. |
| Multi-line comment wrapping | Two `///` lines vs one wrapped line | Copy the exact line breaks from the file. |

## Common traps

- **simcore-file-layout path changes**: `MaterialBrush.swift` → `Material.swift`, and other flat-path moves. Confirm current `Sources/SimulationCore/` layout before reading.
- **Line-wrap differences in markdown tables**: oldString from a spec may wrap a table cell across lines differently than the working file. Copy from the file, not the spec.
- **state/ vs worktree paths**: State files live under `~/.config/opencode/skills/noirpx-loop-v2/state/`, not under the goal worktree. Never read/write them from a goal pass.

## Worktrees root

`/Users/nora/Noirpx-worktrees` holds worktrees only. Specs, briefs, QA reports,
handoff notes, and every other goal artifact are written inside the goal's own
worktree, never in the root. Inside the worktree they go in `.goal/`, which is
gitignored, so they never reach `main`. The global `~/.config/opencode/AGENTS.md`
is the authoritative source for the file-tool rules, and the repository
`AGENTS.md` for the Noirpx worktree rules.

## Link target

Referenced from `AGENTS.md` and `README.md` ("Build and test" → agent
conventions). Guarded by `scripts/edit-convention-check.sh`, run as part of
`scripts/checks.sh --quick/--full/--ios`.
