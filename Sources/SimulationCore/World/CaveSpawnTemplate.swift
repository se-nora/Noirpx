/// Pure internal template for the cave spawn pad and shaft.
/// Contains constants, layout geometry, and the shaft termination rule.
/// No stamping code; the generator calls into this file.
internal enum CaveSpawnTemplate {
    // MARK: - Constants

    /// Width of the body the room and shaft are built for (7 cells).
    static let bodyWidth = FixtureCharacter.width
    /// Height of the body the room and shaft are built for (16 cells).
    static let bodyHeight = FixtureCharacter.height
    /// Headroom above the body inside the room (5 cells; the room is one row taller).
    static let headroom = 5
    /// Wall thickness around the shaft (2 cells).
    static let wallThickness = 2
    /// Shaft interior width (9 cells): the body and 1 cell on each side.
    static let shaftWidth = bodyWidth + 2
    /// Left column of the shaft band (8).
    static let shaftLeft = 8
    /// Left column of the body (19 = shaftLeft + shaftWidth + wallThickness).
    static let bodyLeft = shaftLeft + shaftWidth + wallThickness
    /// Rows from top border down to the pad floor (30).
    static let topInset = bodyHeight + headroom + 9
    /// Clearance radius around room and shaft interiors (10 cells Chebyshev): the
    /// walls, a body and one cell, so no pocket beside a capped shaft can keep a
    /// body from leaving it sideways.
    static let clearanceRadius = wallThickness + bodyWidth + 1
    /// Minimum carved shaft depth including the opening row (32).
    static let minShaftDepth = 32
    /// Maximum carved shaft depth (48).
    static let maxShaftDepth = 48
    /// Minimum rows between cap row and bottom border (2).
    static let minBottomMargin = 2
    /// Smallest world the template fits (34 × 63 cells).
    static let minimumWidth = bodyLeft + bodyWidth + 8
    static let minimumHeight = topInset + minShaftDepth + 1

    // MARK: - Layout

    /// Precomputed layout for a given world size.
    /// Returns nil when the template does not fit (`minimumWidth`, `minimumHeight`).
    struct Layout: Sendable {
        let width: Int
        let height: Int
        let originX: Int
        let originY: Int
        /// Pad floor row (grid row index).
        let padFloorRow: Int
        /// Body occupies rows padFloorRow+1 ... padFloorRow+bodyHeight.
        let bodyTopRow: Int
        /// Headroom occupies rows bodyTopRow+bodyHeight ... bodyTopRow+bodyHeight+headroom-1.
        let headroomTopRow: Int
        /// Ceiling rows (2 rows solid above headroom).
        let ceilingBottomRow: Int
        /// Shaft band columns (inclusive).
        let shaftLeftCol: Int
        let shaftRightCol: Int
        /// Flank wall columns (inclusive pairs).
        let leftFlankLeft: Int
        let leftFlankRight: Int
        let rightFlankLeft: Int
        let rightFlankRight: Int
        /// Right wall columns (inclusive).
        let rightWallLeft: Int
        let rightWallRight: Int
        /// Body columns (inclusive).
        let bodyLeftCol: Int
        let bodyRightCol: Int
        /// Room interior columns (inclusive).
        let roomLeftCol: Int
        let roomRightCol: Int
        /// Room interior rows (inclusive).
        let roomBottomRow: Int
        let roomTopRow: Int
        /// Shaft carve bottom row (determined by termination scan).
        let carveBottomRow: Int
        /// Flank wall bottom row (one above carveBottomRow for open, capRow-1 for cap).
        let wallBottomRow: Int
        /// Termination row for cap case (clamped to >= 2).
        let capRow: Int
        /// Minimum bottom row for open-end scan (padFloorRow - minShaftDepth - 1).
        let minBottomRow: Int
        /// Spawn cell in grid coordinates.
        let spawnCell: (Int, Int)
        /// Maximal footprint (union of dilated room and shaft rects, clipped to 1...w-2 by 1...h-2).
        let maximalFootprint: Set<Int>
        /// Descent in cells from body bottom to shaft end.
        let descent: Int
        /// Whether the termination is an open cave (.openCave) or a cap (.cap).
        let terminationKind: Termination.Kind

        /// Grid row to world Y conversion.
        func worldY(_ gy: Int) -> Int { originY + gy }
        /// Grid column to world X conversion.
        func worldX(_ gx: Int) -> Int { originX + gx }
    }

    /// Termination result from scanning the unmodified grid.
    struct Termination: Equatable, Sendable {
        enum Kind: Equatable, Sendable { case openCave, cap }
        let kind: Kind
        let carveBottomRow: Int
        let wallBottomRow: Int
        let descent: Int
    }

    /// Computes the layout for the given world size.
    /// Returns nil when it is smaller than `minimumWidth` × `minimumHeight`.
    static func layout(width: Int, height: Int) -> Layout? {
        guard width >= minimumWidth, height >= minimumHeight else { return nil }

        let originX = -width / 2
        let originY = -height / 2
        let pf = height - topInset // padFloorRow

        // Derived row indices
        let bodyTopRow = pf + 1
        let headroomTopRow = bodyTopRow + bodyHeight // pf + 17
        let ceilingBottomRow = headroomTopRow + headroom + 1 // pf + 23 (inclusive, headroom=5)

        // Column constants
        let shaftLeftCol = shaftLeft // 8
        let shaftRightCol = shaftLeft + shaftWidth - 1 // 16
        let leftFlankLeft = shaftLeftCol - wallThickness // 6
        let leftFlankRight = shaftLeftCol - 1 // 7
        let rightFlankLeft = shaftRightCol + 1 // 17
        let rightFlankRight = shaftRightCol + wallThickness // 18
        let bodyLeftCol = bodyLeft // 19
        let bodyRightCol = bodyLeft + bodyWidth - 1 // 25
        let roomLeftCol = shaftLeftCol // 8
        // Room interior cols 8...28 (shaft band + wall + body + 3-cell right clearance)
        let roomRightColInterior = bodyRightCol + 3 // 28 (≥3 cells right clearance; width = 21)
        // Room floor at body top row (pf+1); body stands on pad floor at row pf.
        let roomBottomRow = bodyTopRow // pf + 1
        // Room ceiling one row below ceilingBottomRow (pf+22 → 22 tall interior).
        let roomTopRow = ceilingBottomRow - 1 // pf + 22
        let rightWallLeft = roomRightColInterior + wallThickness // 30 (outside room interior)
        let rightWallRight = rightWallLeft + wallThickness - 1 // 31

        // Spec formulas: minBottomRow = pf - minShaftDepth + 1 (so descent = minShaftDepth when opening at minBottomRow)
        // capRow = max(pf - maxShaftDepth + 1, minBottomMargin) (so cap descent = maxShaftDepth when not clamped)
        let minBottomRow = pf - minShaftDepth + 1
        let capRow = max(pf - maxShaftDepth + 1, minBottomMargin) // clamp to >= 2

        // Maximal footprint: dilate room rect and shaft rect by clearanceRadius, clip to interior
        var footprint = Set<Int>()
        let roomRectCols = roomLeftCol...roomRightColInterior
        let roomRectRows = roomBottomRow...roomTopRow
        let shaftRectCols = shaftLeftCol...shaftRightCol
        // Shaft rect rows will use capRow as the bottom (maximal)
        let shaftRectRows = capRow...pf

        func dilateAndAdd(cols: ClosedRange<Int>, rows: ClosedRange<Int>) {
            for gx in (cols.lowerBound - clearanceRadius)...(cols.upperBound + clearanceRadius) {
                for gy in (rows.lowerBound - clearanceRadius)...(rows.upperBound + clearanceRadius) {
                    guard gx >= 1, gx <= width - 2, gy >= 1, gy <= height - 2 else { continue }
                    footprint.insert(gy * width + gx)
                }
            }
        }
        dilateAndAdd(cols: roomRectCols, rows: roomRectRows)
        dilateAndAdd(cols: shaftRectCols, rows: shaftRectRows)

        let spawnCell = (bodyLeftCol, bodyTopRow) // (19, pf+1)

        // We don't know termination yet; pass placeholder, will be overwritten by caller after scan.
        return Layout(
            width: width,
            height: height,
            originX: originX,
            originY: originY,
            padFloorRow: pf,
            bodyTopRow: bodyTopRow,
            headroomTopRow: headroomTopRow,
            ceilingBottomRow: ceilingBottomRow,
            shaftLeftCol: shaftLeftCol,
            shaftRightCol: shaftRightCol,
            leftFlankLeft: leftFlankLeft,
            leftFlankRight: leftFlankRight,
            rightFlankLeft: rightFlankLeft,
            rightFlankRight: rightFlankRight,
            rightWallLeft: rightWallLeft,
            rightWallRight: rightWallRight,
            bodyLeftCol: bodyLeftCol,
            bodyRightCol: bodyRightCol,
            roomLeftCol: roomLeftCol,
            roomRightCol: roomRightColInterior,
            roomBottomRow: roomBottomRow,
            roomTopRow: roomTopRow,
            carveBottomRow: capRow, // placeholder
            wallBottomRow: capRow - 1, // placeholder
            capRow: capRow,
            minBottomRow: minBottomRow,
            spawnCell: spawnCell,
            maximalFootprint: footprint,
            descent: 0, // placeholder
            terminationKind: .cap // placeholder
        )
    }

    /// Rows and columns of the landing floor below an open-cave shaft, and of
    /// the fall above it: the only cells outside the footprint the template may
    /// turn to rock. The floor is the lowest row. It lies a body height below the
    /// opening, so a landed character stands clear of the flank walls, and it is
    /// as wide as the room's footprint because the character can steer while
    /// falling. Nil for a capped shaft, or when the world floor is closer.
    static func landingZone(layout: Layout, termination: Termination) -> (rows: Range<Int>, cols: ClosedRange<Int>)? {
        let floorRow = termination.carveBottomRow - bodyHeight - 1
        guard termination.kind == .openCave, floorRow >= 1 else { return nil }
        return (floorRow..<termination.carveBottomRow,
                1...min(layout.roomRightCol + clearanceRadius, layout.width - 2))
    }

    /// Cells (`gy * width + gx`) that a later connector must not carve: the pad
    /// with its closed room, the shaft with its flank walls, and the end of the
    /// fall. At a capped shaft the lowest body height of the flanks may open, so
    /// the way out is sideways off the cap, never down through it. The landing
    /// floor of an open shaft is not included.
    static func connectorKeepOut(layout: Layout, termination: Termination) -> Set<Int> {
        switch termination.kind {
        case .openCave:
            return closedCells(layout: layout, shaftBottomRow: termination.carveBottomRow)
        case .cap:
            return shaftExitKeepOut(layout: layout, termination: termination)
        }
    }

    /// Cells the shaft exit must not carve: `connectorKeepOut`, but the lowest body
    /// height of an open shaft and its flanks may open like that of a capped one.
    /// Rock in the cavern below can leave too few rows under the shaft's end for a
    /// body to turn sideways there.
    static func shaftExitKeepOut(layout: Layout, termination: Termination) -> Set<Int> {
        var cells = closedCells(layout: layout, shaftBottomRow: termination.carveBottomRow + bodyHeight)
        if termination.kind == .cap {
            for gx in layout.leftFlankLeft...layout.rightFlankRight {
                cells.insert((termination.carveBottomRow - 1) * layout.width + gx)
            }
        }
        return cells
    }

    /// The pad with its closed room, and the shaft with its flank walls from
    /// `shaftBottomRow` up.
    private static func closedCells(layout: Layout, shaftBottomRow: Int) -> Set<Int> {
        var cells = Set<Int>()
        func add(cols: ClosedRange<Int>, rows: ClosedRange<Int>) {
            for gy in rows {
                for gx in cols { cells.insert(gy * layout.width + gx) }
            }
        }
        let shaftTopRow = layout.padFloorRow - 1
        add(cols: layout.leftFlankLeft...layout.rightWallRight, rows: shaftTopRow...layout.ceilingBottomRow)
        add(cols: layout.leftFlankLeft...layout.rightFlankRight, rows: shaftBottomRow...shaftTopRow)
        return cells
    }

    /// Scans the unmodified grid for a full-width two-row opening in the shaft band.
    /// - Parameters:
    ///   - layout: The precomputed layout (must have valid capRow, minBottomRow, shaft band columns).
    ///   - isEmpty: A closure that returns true if the cell at (col, row) in the unmodified grid is .empty.
    /// - Returns: Termination with kind, carveBottomRow, wallBottomRow, and descent.
    static func termination(layout: Layout, isEmpty: (_ col: Int, _ row: Int) -> Bool) -> Termination {
        // Scan from minBottomRow down to capRow (inclusive)
        for r in stride(from: layout.minBottomRow, through: layout.capRow, by: -1) {
            var allEmpty = true
            for c in layout.shaftLeftCol...layout.shaftRightCol {
                if !isEmpty(c, r) || !isEmpty(c, r - 1) {
                    allEmpty = false
                    break
                }
            }
            if allEmpty {
                // Open cave at row r (the upper row of the two-row opening)
                let carveBottomRow = r
                let wallBottomRow = r + 1
                let descent = layout.padFloorRow + 1 - r
                return Termination(kind: .openCave, carveBottomRow: carveBottomRow, wallBottomRow: wallBottomRow, descent: descent)
            }
        }
        // No opening found: cap case
        let carveBottomRow = layout.capRow
        let wallBottomRow = layout.capRow - 1
        let descent = layout.padFloorRow + 1 - layout.capRow
        return Termination(kind: .cap, carveBottomRow: carveBottomRow, wallBottomRow: wallBottomRow, descent: descent)
    }
}