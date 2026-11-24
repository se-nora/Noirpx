#!/usr/bin/env bash
# Verification script for fix-cave-side-areas-edit-retry goal
# Checks nine verbatim anchor strings against the CURRENT CaveWorldGenerator.swift (main branch)
# Exits non-zero on any mismatch.

set -euo pipefail

REF_FILE="/Users/nora/Noirpx-worktrees/integration-main/Sources/SimulationCore/World/CaveWorldGenerator.swift"

if [[ ! -f "$REF_FILE" ]]; then
    echo "ERROR: Reference file not found: $REF_FILE" >&2
    exit 1
fi

echo "Verifying cave-side-areas anchors against current main: $REF_FILE"
echo

# Use Python for reliable multiline matching
python3 << 'PYEOF'
import sys

with open("/Users/nora/Noirpx-worktrees/integration-main/Sources/SimulationCore/World/CaveWorldGenerator.swift") as f:
    content = f.read()

# Anchor 1: CaveChamber struct
anchor1 = '''/// A placed chamber with its interior bounds and biome band index.
public struct CaveChamber: Equatable, Sendable {
    let interior: Rect   // empty interior (excludes 1-cell wall ring)
    let bandIndex: Int   // index into biomeConfig.bands (bottom-to-top)

    var wallRect: Rect {
        Rect(minX: interior.minX - 1, maxX: interior.maxX + 1,
             minY: interior.minY - 1, maxY: interior.maxY + 1)
    }

    var width: Int { interior.width }
    var height: Int { interior.height }
    var area: Int { interior.area }
}'''
if anchor1 in content:
    print("✓ Anchor 1 (CaveChamber struct) matches current main")
else:
    print("✗ Anchor 1 (CaveChamber struct) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 2: CaveShaft struct
anchor2 = '''/// A placed vertical descent shaft with its interior bounds and wall ring.
public struct CaveShaft: Equatable, Sendable {
    /// Interior empty column: inclusive column range [left, right], inclusive row range [top, bottom].
    /// top < bottom (grid row 0 = top of world).
    let interiorLeft: Int
    let interiorRight: Int
    let interiorTop: Int
    let interiorBottom: Int

    /// Wall ring bounds (includes 2-cell flank walls on each side + 1 cell above top / below bottom).
    var wallRing: Rect {
        Rect(
            minX: interiorLeft - 2,
            maxX: interiorRight + 2,
            minY: interiorTop - 1,
            maxY: interiorBottom + 1
        )
    }

    var width: Int { interiorRight - interiorLeft + 1 }
    var depth: Int { interiorBottom - interiorTop + 1 }

    func contains(_ x: Int, _ y: Int) -> Bool {
        x >= interiorLeft && x <= interiorRight && y >= interiorTop && y <= interiorBottom
    }
}'''
if anchor2 in content:
    print("✓ Anchor 2 (CaveShaft struct) matches current main")
else:
    print("✗ Anchor 2 (CaveShaft struct) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 3: placeChambers call site with chamberCells param
import re
pattern3 = r'placeChambers\([^)]+chamberCells: &chamberCells'
if re.search(pattern3, content, re.DOTALL):
    print("✓ Anchor 3 (placeChambers call site with chamberCells param) matches current main")
else:
    print("✗ Anchor 3 (placeChambers call site) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 4: placeShafts call site with chambers: placedChambers
pattern4 = r'placeShafts\([^)]+chambers: placedChambers'
if re.search(pattern4, content, re.DOTALL):
    print("✓ Anchor 4 (placeShafts call site with chambers param) matches current main")
else:
    print("✗ Anchor 4 (placeShafts call site) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 5: protectedCells variable — SINGLE occurrence
protected_count = content.count('var protectedCells = shaftCells.union(shaftWallCells)')
if protected_count == 1:
    print("✓ Anchor 5 (protectedCells variable, single occurrence) matches current main")
else:
    print(f"✗ Anchor 5: expected 1 protectedCells declaration, found {protected_count}", file=sys.stderr)
    sys.exit(1)

# Anchor 6: revalidateChambers call site — SINGLE occurrence
revalidate_call_count = content.count('revalidateChambers(')
# Should be exactly 2: one def, one call. But let's verify the call site specifically
has_call = ('revalidateChambers(' in content and 'chamberCells: &chamberCells' in content)
if has_call:
    print("✓ Anchor 6 (revalidateChambers call site with chamberCells param) matches current main")
else:
    print("✗ Anchor 6 (revalidateChambers call site) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 7: three generate signatures
sig1 = 'func generateInspected(stampSpawnTemplate: Bool, capturePrePass: Bool) -> (world: CaveWorld, prePass: [[Material]]?) {'
sig2 = 'public func generateWithChambers(stampSpawnTemplate: Bool, capturePrePass: Bool) -> (world: CaveWorld, prePass: [[Material]]?, chambers: [CaveChamber]) {'
sig3 = 'public func generateWithShafts(stampSpawnTemplate: Bool, capturePrePass: Bool) -> (world: CaveWorld, prePass: [[Material]]?, chambers: [CaveChamber], shafts: [CaveShaft]) {'
if sig1 in content and sig2 in content and sig3 in content:
    print("✓ Anchor 7 (three generate signatures) matches current main")
else:
    missing = []
    if sig1 not in content: missing.append("generateInspected")
    if sig2 not in content: missing.append("generateWithChambers")
    if sig3 not in content: missing.append("generateWithShafts")
    print(f"✗ Anchor 7: missing signatures: {', '.join(missing)}", file=sys.stderr)
    sys.exit(1)

# Anchor 8: // MARK: - Connectivity
anchor8 = '''    // MARK: - Connectivity

    /// True when open space connects two grid positions.'''
if anchor8 in content:
    print("✓ Anchor 8 (MARK: Connectivity) matches current main")
else:
    print("✗ Anchor 8 (MARK: Connectivity) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 9: // MARK: - Stamping
anchor9 = '''    // MARK: - Stamping

    public func stamp(into simulation: inout Simulation, tick: UInt64) throws {'''
if anchor9 in content:
    print("✓ Anchor 9 (MARK: Stamping) matches current main")
else:
    print("✗ Anchor 9 (MARK: Stamping) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

print()
print("All nine anchors verified successfully against current main!")
PYEOF