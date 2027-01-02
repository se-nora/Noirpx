/// Seeded cave world generation: a larger, multi-material explorable layout.
/// Produces a material grid deterministically from a seed and world size.
/// Stamping into a `Simulation` uses `enqueue` (the only public mutation API)
/// in chunked batches so no giant intermediate command array is retained.

import Foundation

public struct CaveWorldGenerator: Sendable {
    public let seed: UInt64
    public let size: CaveWorldSize
    private let biomeConfig: CaveBiomeConfig
    /// Whether to stamp a `BossArena`. Off, the output is that of a level
    /// without one; on, `CaveWorld.arena` is still nil when none fits.
    private let includesBossArena: Bool

    private var isCollapsedMineBiome: Bool {
        biomeConfig.bands.first?.name.hasPrefix("collapsed mine") == true
    }

    public init(seed: UInt64, width: Int, height: Int, biomeConfig: CaveBiomeConfig? = nil,
                includesBossArena: Bool = false) {
        self.seed = seed
        self.size = CaveWorldSize(width: width, height: height)
        self.biomeConfig = biomeConfig ?? .defaultForHeight(height)
        self.includesBossArena = includesBossArena
    }

    // MARK: - Noise

    func hash2(_ x: Int, _ y: Int) -> UInt64 {
        var z = seed &+ UInt64(bitPattern: Int64(x)) &* 0x9e3779b97f4a7c15
            &+ UInt64(bitPattern: Int64(y)) &* 0xc2b2ae3d27d4eb4f
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        return z ^ (z >> 31)
    }

    private func valueNoise(_ x: Double, _ y: Double) -> Double {
        let x0 = Int(x.rounded(.down))
        let y0 = Int(y.rounded(.down))
        let x1 = x0 + 1
        let y1 = y0 + 1
        let sx = x - Double(x0)
        let sy = y - Double(y0)

        func n(_ xi: Int, _ yi: Int) -> Double {
            Double(hash2(xi, yi) & 0x0000_0000_FFFF_FFFF) / Double(0x1_0000_0000)
        }

        let n00 = n(x0, y0)
        let n10 = n(x1, y0)
        let n01 = n(x0, y1)
        let n11 = n(x1, y1)

        let ix0 = n00 + (n10 - n00) * sx
        let ix1 = n01 + (n11 - n01) * sx
        return ix0 + (ix1 - ix0) * sy
    }

    // MARK: - Placement rules

    /// Dangerous materials never sit within this many cells (Chebyshev
    /// distance) of the spawn or the goal.
    private static let safetyRadius = 12
    /// Lava pools keep at least this many cells (Chebyshev distance) away from
    /// the spawn and the goal.
    private static let lavaRadius = 8
    /// Basins keep this many cells (Chebyshev distance) away from a structure.
    private static let basinStructureMargin = 8
    /// Materials that the safety margin removes from the spawn and goal area,
    /// and that `StructureGenerator` keeps out of a structure and its margin.
    static let dangerous: Set<Material> = [.lava, .acid, .gunpowder, .magicLiquid, .fire]
    /// Materials that the connectivity repair refuses to carve through.
    static let protected: Set<Material> = [
        .water, .sand, .lava, .acid, .gunpowder, .magicLiquid,
        .pitch, .oil, .blood, .ice, .slime, .gold,
    ]

    /// Chebyshev distance in cells between two grid positions.
    private static func cellDistance(_ a: (Int, Int), _ b: (Int, Int)) -> Int {
        max(abs(a.0 - b.0), abs(a.1 - b.1))
    }

    // MARK: - Shared Generation Pipeline

    /// Cavern-first layout: organic caverns with character clearance, joined by
    /// rare connectors and crossed by the main descents, before any material.
    func cavernLayout() -> CavernGenerator.Layout {
        let w = size.width
        let h = size.height
        let spawnLayout = CaveSpawnTemplate.layout(width: w, height: h)
        let footprintRight = (spawnLayout?.maximalFootprint.map { $0 % w }.max() ?? 0) + 2
        return CavernGenerator(
            width: w,
            height: h,
            hash: hash2,
            noise: valueNoise,
            rowBias: (0..<h).map { openness(context: bandContext(for: $0, height: h)) },
            allowsShafts: biomeConfig.bands.contains { $0.rowRange.count >= 34 },
            firstShaftColumn: footprintRight
        ).generate()
    }

    /// Core generation pipeline behind every public and inspection entry point.
    /// `inspectStructureInputs` receives the grid and the excluded cell sets
    /// just before the structure pass, `inspectLavaInputs` the grid just before
    /// lava containment and the cells it keeps empty besides the shaft exit's route,
    /// `inspectBasinInputs` the basin placer and the grid just before it runs.
    private func generateFull(stampSpawnTemplate: Bool, capturePrePass: Bool,
                              inspectStructureInputs: (([[Material]], [Set<Int>]) -> Void)? = nil,
                              inspectLavaInputs: (([[Material]], Set<Int>) -> Void)? = nil,
                              inspectBasinInputs: ((CaveBasinPlacer, [[Material]]) -> Void)? = nil)
        -> (world: CaveWorld, prePass: [[Material]]?, shafts: [CaveShaft], exit: ShaftExitReport,
            basins: [CaveBasin]) {
        let w = size.width
        let h = size.height
        let originX = -w / 2
        let originY = -h / 2

        var grid = [[Material]](repeating: [Material](repeating: .solid, count: w), count: h)

        func countMaterial(_ grid: [[Material]], _ material: Material) -> Int {
            var c = 0
            for row in grid {
                for cell in row where cell == material { c += 1 }
            }
            return c
        }

        let caverns = cavernLayout()
        for gy in 0..<h {
            for gx in 0..<w where caverns.open[gy * w + gx] {
                grid[gy][gx] = .empty
            }
        }
        // Connectors stay clear of the sand, pocket, and material passes.
        let tunnelCells = caverns.connectorCells
        let shaftCells = caverns.shaftCells

        // Sand drifts on flat cavern floors. Each drift rests on rock on all three
        // cells below, so no sand falls or slides once the world starts: in open
        // caverns, sand placed at a ceiling would bury whatever stands beneath it.
        for gy in 1..<(h - 1) {
            for gx in 1..<(w - 1) {
                guard grid[gy][gx] == .empty,
                      (gx - 1...gx + 1).allSatisfy({ grid[gy - 1][$0] == .solid }) else { continue }
                let key = gy * w + gx
                guard !tunnelCells.contains(key), !shaftCells.contains(key) else { continue }
                if hash2(originX + gx * 13, originY + gy * 7) % 9 == 0 { grid[gy][gx] = .sand }
            }
        }

        // Shared placement budget with per-band quotas for globally-capped materials.
        // Declared before the pocket passes so every placement phase spends
        // from the same ledger.
        var budget = PlacementBudget.make(numBands: biomeConfig.bands.count)
        let globalCaps: [Material: Int] = [
            .gunpowder: max(2, (w * h) / 400),
            .ice: max(2, (w * h) / 800),
            .slime: max(2, (w * h) / 700),
            .acid: max(1, (w * h) / 1800),
            .lava: max(1, (w * h) / 2500),
            .blood: max(2, (w * h) / 800),
            // Terrain tiers: tight caps keep the caverns open.
            .topsoil: max(2, (w * h) / 2000),
            .sandstone: max(2, (w * h) / 2500),
            .denseRock: max(2, (w * h) / 2500),
            .volcanicRock: max(2, (w * h) / 2500),
            .permafrost: max(1, (w * h) / 4000),
            .coal: max(1, (w * h) / 4000),
            .wood: max(1, (w * h) / 4000),
            .metal: max(1, (w * h) / 8000),
            .glass: max(1, (w * h) / 8000),
        ]
        budget.initializeGlobalQuotas(bands: biomeConfig.bands, width: w, height: h, globalCaps: globalCaps)

        // Pitch and oil pockets: small 3-8 cell clusters. The pocket budget is
        // band-local; the anchor cell's band supplies the pitch density gate.
        outerPocket: for gy in 1..<(h - 1) {
            let info = bandInfo(for: gy, height: h)
            for gx in 1..<(w - 1) {
                let limit = bandPocketLimit(band: info.context.band, width: w)
                guard budget.pocketCount(band: info.index) < limit else { continue }
                guard grid[gy][gx] == .empty else { continue }
                // Pockets rest on rock; open caverns must not fill with floating clusters.
                guard grid[gy - 1][gx] == .solid else { continue }
                guard !tunnelCells.contains(gy * w + gx) && !shaftCells.contains(gy * w + gx) else { continue }
                let hsh = hash2(originX + gx * 31, originY + gy * 17)
                // Gate by pitch multiplier.
                let pitchDiv = effectiveDivisor(13, multiplier: effectiveMultiplier(for: .pitch, context: info.context))
                guard hsh % UInt64(pitchDiv) == 0 else { continue }
                // Edge margin for pitch (pitch/oil share params).
                guard !shouldSkipEdgeMargin(context: info.context, material: .pitch) else { continue }
                // Split independently of the density divisor: an even divisor would make
                // `hsh % 2 == 0` always true and leave oil unreachable.
                let material: Material = ((hsh / UInt64(pitchDiv)) % 2 == 0) ? .pitch : .oil
                let targetSize = 3 + Int(hsh % 6) // 3..8
                var cluster: [(Int, Int)] = [(gx, gy)]
                var frontier: [(Int, Int)] = [(gx, gy)]
                var inCluster = Set<Int>()
                inCluster.insert(gy * w + gx)
                while cluster.count < targetSize, !frontier.isEmpty {
                    let (cx, cy) = frontier.removeFirst()
                    let nbrs = [(cx + 1, cy), (cx - 1, cy), (cx, cy + 1), (cx, cy - 1)]
                    for (nx, ny) in nbrs {
                        guard nx >= 0, ny >= 0, nx < w, ny < h else { continue }
                        guard grid[ny][nx] == .empty else { continue }
                        let key = ny * w + nx
                        guard !tunnelCells.contains(key) && !shaftCells.contains(key) else { continue }
                        guard !inCluster.contains(key) else { continue }
                        inCluster.insert(key)
                        cluster.append((nx, ny))
                        frontier.append((nx, ny))
                        if cluster.count >= targetSize { break }
                    }
                }
                for (cx, cy) in cluster {
                    grid[cy][cx] = material
                }
                budget.recordPocket(band: info.index)
            }
        }

        // Enforce solid border walls.
        enforceBorders(grid: &grid, width: w, height: h)

        // Spawn and goal: extremes of empty space. They are chosen before the
        // material pass so the placement rules can keep hazards away from them,
        // and they stay empty afterwards.
        var layout: CaveSpawnTemplate.Layout? = nil
        if stampSpawnTemplate {
            layout = CaveSpawnTemplate.layout(width: w, height: h)
        }

        var spawnCell: (Int, Int) = (w / 2, h / 2)
        var goalCell: (Int, Int) = (w / 2, h / 2)
        var useTemplate = false
        if let candidateLayout = layout {
            // Goal candidates are empties outside the maximal footprint.
            var candidates: [(Int, Int)] = []
            for gy in 0..<h {
                for gx in 0..<w {
                    if grid[gy][gx] == .empty && !candidateLayout.maximalFootprint.contains(gy * w + gx) {
                        candidates.append((gx, gy))
                    }
                }
            }
            if candidates.isEmpty {
                // No candidate outside footprint: skip template, fall back to natural selection.
                layout = nil
            } else {
                // Lexicographic max (by x, then y) for goal.
                goalCell = candidates.max(by: { ($0.0, $0.1) < ($1.0, $1.1) })!
                // Natural spawn is still the lexicographic min of all empties.
                var allEmpties: [(Int, Int)] = []
                for gy in 0..<h {
                    for gx in 0..<w {
                        if grid[gy][gx] == .empty {
                            allEmpties.append((gx, gy))
                        }
                    }
                }
                spawnCell = allEmpties.min(by: { ($0.0, $0.1) < ($1.0, $1.1) })!
                useTemplate = true
            }
        }

        if !useTemplate {
            // Natural selection (original behavior).
            var empties: [(Int, Int)] = []
            for gy in 0..<h {
                for gx in 0..<w {
                    if grid[gy][gx] == .empty {
                        empties.append((gx, gy))
                    }
                }
            }
            if empties.isEmpty {
                spawnCell = (w / 2, h / 2)
                goalCell = (w / 2, h / 2)
            } else {
                spawnCell = empties.min(by: { ($0.0, $0.1) < ($1.0, $1.1) })!
                goalCell = empties.max(by: { ($0.0, $0.1) < ($1.0, $1.1) })!
            }
        }

        // Sealed vaults: reward clusters buried in solid rock, reachable by digging.
        let vaults = VaultGenerator(width: w, height: h, hash: hash2).place(
            grid: &grid,
            spawn: layout?.spawnCell ?? spawnCell,
            goal: goalCell,
            footprint: layout?.maximalFootprint ?? []
        )
        let vaultCells = vaults.reduce(into: Set<Int>()) {
            $0.formUnion($1.wallCells)
            $0.formUnion($1.interiorCells)
        }

        // MARK: New material placement (cave materials follow-up)

        // Magic liquid: 1-3 single-cell doses buried deep in the rock.
        placeMagicLiquid(grid: &grid, width: w, height: h, originX: originX, originY: originY,
                         spawn: spawnCell, goal: goalCell, budget: &budget,
                         shaftCells: shaftCells,
                         vaultCells: vaultCells,
                         footprint: layout?.maximalFootprint ?? [])

        // Gold: veins embedded in solid rock plus exposed nuggets on cave floors.
        placeGold(grid: &grid, width: w, height: h, originX: originX, originY: originY,
                  tunnelCells: tunnelCells, spawn: spawnCell, goal: goalCell, budget: &budget,
                  shaftCells: shaftCells,
                  vaultCells: vaultCells)

        // Gunpowder: thin seams inside the rock beside pitch and oil pockets.
        let gunpowderCells = placeGunpowder(grid: &grid, width: w, height: h,
                                            originX: originX, originY: originY,
                                            spawn: spawnCell, goal: goalCell, budget: &budget,
                                            shaftCells: shaftCells,
                                            vaultCells: vaultCells)

        // Ice: patches in the upper, shallow caves.
        placeIce(grid: &grid, width: w, height: h, originX: originX, originY: originY,
                 tunnelCells: tunnelCells, spawn: spawnCell, goal: goalCell, budget: &budget,
                 shaftCells: shaftCells,
                 vaultCells: vaultCells)

        // Slime: small pockets at mid depth.
        placeSlime(grid: &grid, width: w, height: h, originX: originX, originY: originY,
                   tunnelCells: tunnelCells, spawn: spawnCell, goal: goalCell, budget: &budget,
                   shaftCells: shaftCells,
                   vaultCells: vaultCells)

        // Acid: rare sealed pockets in the lower rock.
        placeAcid(grid: &grid, width: w, height: h, originX: originX, originY: originY,
                  spawn: spawnCell, goal: goalCell, budget: &budget,
                  shaftCells: shaftCells,
                  vaultCells: vaultCells)

        // Lava: rare deep pools walled by solid rock.
        let lavaCells = placeLava(grid: &grid, width: w, height: h, originX: originX, originY: originY,
                                  tunnelCells: tunnelCells, spawn: spawnCell, goal: goalCell, budget: &budget,
                                  shaftCells: shaftCells,
                                  vaultCells: vaultCells)

        // Blood: small pools next to oil pockets.
        placeBlood(grid: &grid, width: w, height: h, originX: originX, originY: originY,
                   tunnelCells: tunnelCells, spawn: spawnCell, goal: goalCell, budget: &budget,
                   shaftCells: shaftCells,
                   vaultCells: vaultCells)

        for tier in Self.terrainTiers {
            placeTier(tier, grid: &grid, width: w, height: h, originX: originX, originY: originY,
                      tunnelCells: tunnelCells, spawn: spawnCell, goal: goalCell, budget: &budget,
                      shaftCells: shaftCells,
                      vaultCells: vaultCells)
        }

        // Connectivity repair runs after the material pass so a pocket that blocks
        // a passage cannot strand the player. It never opens a vault.
        var protectedCells = shaftCells.union(vaultCells)
        repairConnectivity(grid: &grid, width: w, height: h,
                           protectedCells: vaultCells,
                           tunnelWidth: CavernGenerator.clearanceWidth,
                           tunnelHeight: CavernGenerator.clearanceHeight)

        // Natural-generation safety net: if spawn cannot reach goal after repair,
        // carve a direct route (without cutting through pocket walls or room interiors).
        if layout == nil && !emptyPathExists(grid: grid, width: w, height: h,
                                             from: spawnCell, to: goalCell) {
            carveDirectRoute(grid: &grid, width: w, height: h,
                             from: spawnCell, to: goalCell,
                             protectedCells: vaultCells,
                             tunnelWidth: CavernGenerator.clearanceWidth,
                             tunnelHeight: CavernGenerator.clearanceHeight)
        }

        let bodyConnector = CaveBodyConnector(generator: self)

        // Template pass: stamp the spawn pad and shaft over the material passes and
        // connectivity repair. The safety margin, sealHazards, structures, support
        // removal, the boss arena, containLava and AcidContainment follow; only the
        // basins go in after them.
        var finalSpawnCell2 = spawnCell
        var finalGoalCell2 = goalCell
        var landingCells = Set<Int>()
        var connectorKeepOut = Set<Int>()
        var exitKeepOut = Set<Int>()
        var exit = ShaftExitReport()
        if let layout = layout {
            // Scan termination on the unmodified grid (pre-pass).
            let term = CaveSpawnTemplate.termination(layout: layout) { gx, gy in
                guard gx >= 0, gx < w, gy >= 0, gy < h else { return false }
                return grid[gy][gx] == .empty
            }
            connectorKeepOut = CaveSpawnTemplate.connectorKeepOut(layout: layout, termination: term)

            // 1. Purge: footprint cells that are not .empty or .solid become .solid.
            for key in layout.maximalFootprint {
                let gy = key / w
                let gx = key % w
                let mat = grid[gy][gx]
                if mat != Material.empty && mat != Material.solid {
                    grid[gy][gx] = Material.solid
                }
            }

            // 2. Solid shell.
            // Pad block: cols leftFlankLeft...rightWallRight, rows pf-1...ceilingBottomRow
            for gy in (layout.padFloorRow - 1)...layout.ceilingBottomRow {
                for gx in layout.leftFlankLeft...layout.rightWallRight {
                    grid[gy][gx] = .solid
                }
            }
            // Shaft block: cols leftFlankLeft...rightFlankRight, rows wallBottom...pf-1
            for gy in term.wallBottomRow...(layout.padFloorRow - 1) {
                for gx in layout.leftFlankLeft...layout.rightFlankRight {
                    grid[gy][gx] = .solid
                }
            }

            // 3. Carve (empty).
            // Room: cols roomLeftCol...roomRightCol, rows padFloorRow+1...roomTopRow
            for gy in (layout.padFloorRow + 1)...layout.roomTopRow {
                for gx in layout.roomLeftCol...layout.roomRightCol {
                    grid[gy][gx] = .empty
                }
            }
            // Shaft and opening: cols shaftLeftCol...shaftRightCol, rows carveBottom...pf
            for gy in term.carveBottomRow...layout.padFloorRow {
                for gx in layout.shaftLeftCol...layout.shaftRightCol {
                    grid[gy][gx] = .empty
                }
            }

            // Track the template-carved shaft cells so sealHazards doesn't fill them back in.
            for gy in term.carveBottomRow...layout.padFloorRow {
                for gx in layout.shaftLeftCol...layout.shaftRightCol {
                    protectedCells.insert(gy * w + gx)
                }
            }

            // A shaft that opens into a cavern gets a landing floor, so the fall
            // from the pad stays survivable; hazards above the floor are removed.
            // Vaults keep their cells.
            if let zone = CaveSpawnTemplate.landingZone(layout: layout, termination: term) {
                for gy in zone.rows {
                    for gx in zone.cols where !vaultCells.contains(gy * w + gx) {
                        if gy == zone.rows.lowerBound {
                            grid[gy][gx] = .solid
                            landingCells.insert(gy * w + gx)
                        } else if grid[gy][gx] != .empty {
                            grid[gy][gx] = .solid
                        }
                    }
                }
            }

            // Template spawn overrides natural spawn.
            finalSpawnCell2 = layout.spawnCell
            // Goal was already chosen outside footprint; keep it.
            finalGoalCell2 = goalCell

            // Template connectivity safety net: ensure spawn pad connects to shaft bottom.
            // This matches the test's allowed modification model (2-cell L-shape).
            let shaftBottomX = layout.shaftLeftCol
            let shaftBottomY = term.carveBottomRow
            if shaftBottomY >= 0 && shaftBottomY < h {
                carveTemplateSpawnRoute(grid: &grid, width: w, height: h,
                                        from: layout.spawnCell,
                                        to: (shaftBottomX, shaftBottomY))

                // Additional safety net: ensure shaft bottom connects to goal (world goal).
                // Uses BFS to find path around protected cells. Only runs if needed.
                if !emptyPathExists(grid: grid, width: w, height: h,
                                    from: (shaftBottomX, shaftBottomY), to: finalGoalCell2) {
                    // For the template case, also protect the template shaft's flank walls
                    // (from capRow-1 to padFloorRow-1) and the support cells
                    // under the body (padFloorRow, bodyLeftCol...bodyRightCol) which must
                    // stay solid for the spawn contract.
                    var netProtectedCells = vaultCells.union(landingCells)
                    if stampSpawnTemplate {
                        let flankCols = [layout.leftFlankLeft, layout.leftFlankRight,
                                         layout.rightFlankLeft, layout.rightFlankRight]
                        let wallTopRow = layout.capRow - 1
                        let wallBottomRow = layout.padFloorRow - 1
                        for gy in wallTopRow...wallBottomRow {
                            for gx in flankCols {
                                netProtectedCells.insert(gy * w + gx)
                            }
                        }
                        // Protect support cells under the body at padFloorRow
                        for gx in layout.bodyLeftCol...layout.bodyRightCol {
                            netProtectedCells.insert(layout.padFloorRow * w + gx)
                        }
                    }
                    carveConnectedRoute(grid: &grid, width: w, height: h,
                                        from: (shaftBottomX, shaftBottomY), to: finalGoalCell2,
                             protectedCells: netProtectedCells,
                                        tunnelWidth: CavernGenerator.clearanceWidth,
                                        tunnelHeight: CavernGenerator.clearanceHeight)
                }
            }

            // The nets above join single cells. The body needs its own way
            // out of the shaft, which the passes below leave open.
            exitKeepOut = vaultCells.union(landingCells)
                .union(CaveSpawnTemplate.shaftExitKeepOut(layout: layout, termination: term))
            let first = bodyConnector.openShaftExit(grid: &grid, spawn: finalSpawnCell2, keepOut: exitKeepOut)
            exit.first = first
            if case .carved(let cells, let route) = first {
                exit.cells = cells
                exit.route = route
            }
            protectedCells.formUnion(exit.cells)
        }

        // Post-template safety margin: run for template case so dangerous materials
        // near the final spawn/goal are cleared. The template-safe carve below
        // handles spawn-pad-to-shaft-bottom connectivity; spawn-to-cave connectivity
        // is guaranteed by repairConnectivity before stamping.
        if layout != nil {
            applySafetyMargin(grid: &grid, width: w, height: h,
                             spawn: finalSpawnCell2, goal: finalGoalCell2)
        }

        // Restore the containment of the placed hazards after the tunnel carving
        // above (carveDirectRoute runs after repairConnectivity, so sealHazards must
        // follow both). Later passes can still open a pool; containLava, which
        // only AcidContainment and the basins follow, closes lava again.
        sealHazards(grid: &grid, width: w, height: h,
                    lavaCells: lavaCells, gunpowderCells: gunpowderCells,
                    shaftCells: protectedCells.union(exit.route))

        // Biome structures go into rock no earlier pass relies on; the passes
        // below touch only the border, the spawn and goal cells, and cells
        // over open space, so the stamped footprints survive them.
        let excluded = [shaftCells, tunnelCells, vaultCells, layout?.maximalFootprint ?? [], landingCells,
                        exit.cells]
        inspectStructureInputs?(grid, excluded)
        let structures = StructureGenerator(width: w, height: h, hash: hash2).place(
            grid: &grid,
            bands: biomeConfig.bands,
            anchors: [finalSpawnCell2, finalGoalCell2],
            excluded: excluded
        )

        // The border walls and the spawn/goal cells survive every carve.
        enforceBorders(grid: &grid, width: w, height: h)
        // Skip writing spawn cell when stamped (could punch a hole in a template wall).
        if layout == nil {
            grid[finalSpawnCell2.1][finalSpawnCell2.0] = .empty
        }
        grid[finalGoalCell2.1][finalGoalCell2.0] = .empty
        removeUnsupported(grid: &grid, width: w, height: h)

        // The boss arena goes into the finished cave; the placer reconnects
        // the spawn to its door and to the goal.
        let structureCells = structures.map { $0.wallCells.union($0.interiorMaterials.keys) }
        var arena: BossArena?
        if includesBossArena {
            let placement = BossArenaPlacer(generator: self).place(
                grid: &grid,
                spawn: finalSpawnCell2,
                goal: finalGoalCell2,
                excluded: [vaultCells, connectorKeepOut, landingCells] + structureCells,
                avoiding: exit.cells
            )
            arena = placement?.arena
            exit.arenaRetried = placement?.retried ?? false
        }

        // Hazard sealing can wall off the spawn room where the first pass found
        // the way open and carved no route to protect. The arena placer keeps a
        // body's way to its door, not to the rest of the cave, and a retried arena
        // may lie over the exit. So the finished cave is checked again.
        if layout != nil {
            var keepOut = structureCells.reduce(exitKeepOut) { $0.union($1) }
            if let rect = arena?.outerRect {
                for y in (rect.minY - 1)...(rect.maxY + 1) {
                    for x in (rect.minX - 1)...(rect.maxX + 1) { keepOut.insert((y - originY) * w + x - originX) }
                }
            }
            let last = bodyConnector.openShaftExit(grid: &grid, spawn: finalSpawnCell2, keepOut: keepOut)
            exit.last = last
            switch last {
            case .alreadyOpen(let route):
                exit.route.formUnion(route)
            case .carved(let cells, let route):
                removeUnsupported(grid: &grid, width: w, height: h)
                exit.cells.formUnion(cells)
                exit.route.formUnion(route)
            case .noRoute, .spawnBlocked:
                break
            }
        }

        // Containment follows every pass that opens cells: carving, support removal and
        // the arena can all open the side or floor of a pool. It keeps the way out
        // of the spawn shaft: lava beside the route becomes rock, not the route.
        var keepEmpty = protectedCells.union(layout?.maximalFootprint ?? [])
        keepEmpty.insert(finalSpawnCell2.1 * w + finalSpawnCell2.0)
        keepEmpty.insert(finalGoalCell2.1 * w + finalGoalCell2.0)
        if let rect = arena?.outerRect {
            for y in rect.minY...rect.maxY {
                for x in rect.minX...rect.maxX { keepEmpty.insert((y - originY) * w + x - originX) }
            }
        }
        inspectLavaInputs?(grid, keepEmpty)
        keepEmpty.formUnion(exit.route)
        let placer = BossArenaPlacer(generator: self)
        containLava(grid: &grid, width: w, height: h, keepEmpty: keepEmpty) { before, after in
            placer.keepsRoutes(before: before, after: after, spawn: finalSpawnCell2, goal: finalGoalCell2,
                               arena: arena)
        }
        AcidContainment(width: w, height: h).contain(
            grid: &grid,
            protected: structures.reduce(into: Set<Int>()) {
                $0.formUnion($1.wallCells)
                $0.formUnion($1.interiorMaterials.keys)
            })

        // Open liquid basins go in last, into rock of the finished cave, so no
        // later pass can cut one open and containment never reads one as a
        // breach. They keep off the ways through the cave, but may sink into a
        // levelled ledge.
        var basinExcluded = keepEmpty.union(tunnelCells.subtracting(caverns.ledgeCells))
        for cells in [shaftCells, vaultCells, exit.cells, landingCells, connectorKeepOut]
            + structures.map({ marginCells(of: $0) }) {
            basinExcluded.formUnion(cells)
        }
        let basinPlacer = makeBasinPlacer(spawn: finalSpawnCell2, goal: finalGoalCell2, excluded: basinExcluded)
        inspectBasinInputs?(basinPlacer, grid)
        let basins = basinPlacer.place(in: &grid)

        // Capture pre-pass grid if requested.
        var prePassGrid: [[Material]]? = nil
        if capturePrePass {
            prePassGrid = grid
        }

        // Build cell dictionary (non-empty only).
        var cells: [CellPosition: Material] = [:]
        for gy in 0..<h {
            for gx in 0..<w {
                let material = grid[gy][gx]
                guard material != .empty else { continue }
                cells[CellPosition(x: originX + gx, y: originY + gy)] = material
            }
        }

        let extents: CaveWorldExtents
        if cells.isEmpty {
            extents = CaveWorldExtents(minX: originX, maxX: originX + w - 1,
                                      minY: originY, maxY: originY + h - 1)
        } else {
            let xs = cells.keys.map { (pos: CellPosition) in pos.x }
            let ys = cells.keys.map { (pos: CellPosition) in pos.y }
            extents = CaveWorldExtents(minX: xs.min()!, maxX: xs.max()!,
                                      minY: ys.min()!, maxY: ys.max()!)
        }
        let world = CaveWorld(
            seed: seed,
            size: size,
            extents: extents,
            spawn: CellPosition(x: originX + finalSpawnCell2.0, y: originY + finalSpawnCell2.1),
            goal: CellPosition(x: originX + finalGoalCell2.0, y: originY + finalGoalCell2.1),
            cells: cells,
            vaults: vaults,
            structures: structures,
            arena: arena
        )
        return (world, prePassGrid, caverns.shafts, exit, basins)
    }

    /// The basin pass over the finished grid, with the bands' pool budgets and the
    /// biome's liquid chances.
    private func makeBasinPlacer(spawn: (Int, Int), goal: (Int, Int), excluded: Set<Int>) -> CaveBasinPlacer {
        let originX = -size.width / 2
        let originY = -size.height / 2
        let bands = biomeConfig.bands.map { band in
            let limit = bandPoolLimit(band: band, width: size.width)
            return CaveBasinPlacer.Band(rows: band.rowRange, pools: limit, puddles: limit)
        }
        return CaveBasinPlacer(
            width: size.width,
            height: size.height,
            bands: bands,
            spawn: spawn,
            goal: goal,
            safetyRadius: Self.safetyRadius,
            excluded: excluded,
            chance: biomeConfig.basinChance(of:),
            ambient: ThermalCellState.temperature(celsius: biomeConfig.ambientCelsius),
            hash: { hash2(originX + $0 * 113, originY + $1 * 89) }
        )
    }

    /// Keys of a structure's footprint and of every cell a basin must leave
    /// around it.
    private func marginCells(of structure: CaveStructure) -> Set<Int> {
        let template = structure.kind.template
        let centerX = structure.center.x + size.width / 2
        let centerY = structure.center.y + size.height / 2
        let reachX = template.halfWidth + 1 + Self.basinStructureMargin
        let reachY = template.halfHeight + 1 + Self.basinStructureMargin
        var cells = Set<Int>()
        for gy in max(0, centerY - reachY)...min(size.height - 1, centerY + reachY) {
            for gx in max(0, centerX - reachX)...min(size.width - 1, centerX + reachX) {
                cells.insert(gy * size.width + gx)
            }
        }
        return cells
    }

    // MARK: - Generation

    public func generate() -> CaveWorld {
        return generateInspected(stampSpawnTemplate: true, capturePrePass: false).world
    }

    /// Internal inspection entry point used by tests.
    /// - Parameters:
    ///   - stampSpawnTemplate: When true, stamps the spawn pad and shaft (default); lava containment still runs.
    ///   - capturePrePass: When true, captures the grid state after revalidation, just before the template pass.
    /// - Returns: The generated world and optionally the pre-pass grid.
    func generateInspected(stampSpawnTemplate: Bool, capturePrePass: Bool) -> (world: CaveWorld, prePass: [[Material]]?) {
        let full = generateFull(stampSpawnTemplate: stampSpawnTemplate, capturePrePass: capturePrePass)
        return (full.world, full.prePass)
    }

    /// Internal inspection entry point used by tests: the world and what the
    /// shaft exit passes did.
    func generateExitInspected() -> (world: CaveWorld, exit: ShaftExitReport) {
        let full = generateFull(stampSpawnTemplate: true, capturePrePass: false)
        return (full.world, full.exit)
    }

    /// Internal inspection entry point used by tests: the world, what the shaft
    /// exit passes did, the grid just before lava containment, and the cells that
    /// containment keeps empty besides the exit's route.
    func generateLavaInspected() -> (world: CaveWorld, exit: ShaftExitReport, grid: [[Material]], keepEmpty: Set<Int>) {
        var uncontained: [[Material]] = []
        var keptEmpty = Set<Int>()
        let full = generateFull(stampSpawnTemplate: true, capturePrePass: false, inspectLavaInputs: { grid, keepEmpty in
            uncontained = grid
            keptEmpty = keepEmpty
        })
        return (full.world, full.exit, uncontained, keptEmpty)
    }

    /// Internal inspection entry point used by tests: the world, its basins, the
    /// grid just before they were placed, what the shaft exit passes did, and the
    /// placer that ran.
    func generateBasinInspected() -> (world: CaveWorld, basins: [CaveBasin], before: [[Material]],
                                      exit: ShaftExitReport, placer: CaveBasinPlacer) {
        var before: [[Material]] = []
        var placer: CaveBasinPlacer?
        let full = generateFull(stampSpawnTemplate: true, capturePrePass: false, inspectBasinInputs: { inputs, grid in
            placer = inputs
            before = grid
        })
        return (full.world, full.basins, before, full.exit, placer!)
    }

    /// Internal inspection entry point that also returns placed shafts.
    /// Used by tests to verify shaft placement properties.
    /// Returns: (world, prePassGrid, shafts)
    public func generateWithShafts(stampSpawnTemplate: Bool, capturePrePass: Bool) -> (world: CaveWorld, prePass: [[Material]]?, shafts: [CaveShaft]) {
        let full = generateFull(stampSpawnTemplate: stampSpawnTemplate, capturePrePass: capturePrePass)
        return (full.world, full.prePass, full.shafts)
    }

    /// Internal inspection entry point used by tests: the world, the grid just
    /// before the structure pass, and the union of the cells it must avoid.
    func generateStructureInspected() -> (world: CaveWorld, preStructureGrid: [[Material]], excludedCells: Set<Int>) {
        var preStructureGrid: [[Material]] = []
        var excludedCells = Set<Int>()
        let world = generateFull(stampSpawnTemplate: true, capturePrePass: false) { grid, excluded in
            preStructureGrid = grid
            excludedCells = excluded.reduce(into: Set<Int>()) { $0.formUnion($1) }
        }.world
        return (world, preStructureGrid, excludedCells)
    }

    // MARK: - Biome band context

    /// Index of the band containing grid row `gy` (bands searched bottom-to-top).
    private func bandIndex(for gy: Int, height: Int) -> Int {
        for (i, band) in biomeConfig.bands.enumerated().reversed() {
            if band.rowRange.contains(gy) { return i }
        }
        return 0
    }

    /// Per-row biome context with interpolation weight for transition rows.
    func bandContext(for gy: Int, height: Int) -> BandContext {
        let bands = biomeConfig.bands
        let R = biomeConfig.transitionRows

        func findBand(_ row: Int) -> Int {
            for (i, band) in bands.enumerated().reversed() {
                if band.rowRange.contains(row) { return i }
            }
            return 0
        }

        let idx = findBand(gy)
        let band = bands[idx]

        // Determine if this row is a transition row between this band and the next.
        // Bands are bottom-to-top: bands[0] = bottom (high gy), bands[last] = top (low gy).
        // Transition at top edge (lowerBound) blends with band above in world = idx + 1.
        // Transition at bottom edge (upperBound) blends with band below in world = idx - 1.
        let currentIdx = idx
        var adjacentIdx: Int? = nil
        var weight: Double = 1.0

        if gy == band.rowRange.lowerBound, idx < bands.count - 1 {
            // Top edge of this band: transition with band above in world (idx + 1).
            adjacentIdx = idx + 1
            let dist = 0
            weight = Double(R - dist) / Double(R + 1)
        } else if gy == band.rowRange.upperBound, idx > 0 {
            // Bottom edge of this band: transition with band below in world (idx - 1).
            adjacentIdx = idx - 1
            let dist = 0
            weight = Double(R - dist) / Double(R + 1)
        }

        let adjacentBand = adjacentIdx.map { bands[$0] }
        return BandContext(
            band: band,
            adjacentBand: adjacentBand,
            bandIndex: currentIdx,
            weight: weight
        )
    }

    /// Terrain tiers placed only in bands that list them; every other material
    /// defaults to full density in a band that does not.
    private static let bandListedMaterials = Set(terrainTiers.map(\.material))

    /// Effective density multiplier for `material` at the given context (interpolated across transitions).
    func effectiveMultiplier(for material: Material, context: BandContext) -> Double {
        let listed = context.band.densities[material]?.multiplier
        guard let base = listed ?? (Self.bandListedMaterials.contains(material) ? nil : 1.0) else { return 0 }
        guard let adj = context.adjacentBand,
              let adjMult = adj.densities[material]?.multiplier,
              context.weight < 1.0 else { return base }
        return base * (1.0 - context.weight) + adjMult * context.weight
    }

    /// Openness bias of a row for the cavern layout: bands with a higher carve
    /// threshold are more open. Transition rows interpolate between bands.
    private func openness(context: BandContext) -> Double {
        var threshold = context.band.carveThreshold
        if let adj = context.adjacentBand, context.weight < 1.0 {
            threshold = threshold * (1.0 - context.weight) + adj.carveThreshold * context.weight
        }
        return (threshold - 0.34) * 0.5
    }

    /// Band index and context for a grid row.
    private func bandInfo(for gy: Int, height: Int) -> (index: Int, context: BandContext) {
        let context = bandContext(for: gy, height: height)
        return (index: context.bandIndex, context: context)
    }

    /// Effective hash divisor for a placement: a higher density multiplier yields a
    /// smaller divisor, so `hsh % divisor == 0` fires more often.
    private func effectiveDivisor(_ base: Int, multiplier: Double) -> Int {
        guard multiplier > 0 else { return Int.max }
        let d = Double(base) / multiplier
        return max(1, Int(d.rounded(.down)))
    }

    /// True when placement of `material` should be skipped within `edgeMargin` of a band edge.
    private func shouldSkipEdgeMargin(context: BandContext, material: Material) -> Bool {
        let margin = context.band.densities[material]?.edgeMargin ?? 0
        guard margin > 0 else { return false }
        // Caller is responsible for row-specific checks using band.rowRange bounds.
        return false
    }

    /// Scan order: transition rows first, then interior rows.
    /// `baseOrder: .bottomUp` scans from bottom (deep band) upward;
    /// `.topDown` scans from top (surface band) downward.
    private func scanOrder(height: Int, config: CaveBiomeConfig, baseOrder: ScanDirection) -> [Int] {
        let R = config.transitionRows
        var transitionRowsSet: Set<Int> = []
        var baseOrderRows: [Int] = []

        for (i, band) in config.bands.enumerated() {
            let range = band.rowRange
            let bandHeight = range.count
            let k = min(R, bandHeight / 2)

            // Bands are bottom-to-top: bands[0] = bottom (high gy), bands[last] = top (low gy).
            // lowerBound = top edge, upperBound = bottom edge.
            // Transition with next band up (i-1) at this band's lower rows.
            if i > 0 {
                for offset in 0..<k {
                    transitionRowsSet.insert(range.lowerBound + offset)
                }
            }
            // Transition with previous band down (i+1) at this band's upper rows.
            if i < config.bands.count - 1 {
                for offset in 0..<k {
                    transitionRowsSet.insert(range.upperBound - offset)
                }
            }
            for row in range where !transitionRowsSet.contains(row) {
                baseOrderRows.append(row)
            }
        }

        // bottomUp scans from bottom of world (high gy) to top → descending row order.
        // topDown scans from top of world (low gy) to bottom → ascending row order.
        let sortedTransition = transitionRowsSet.sorted { baseOrder == .bottomUp ? $0 > $1 : $0 < $1 }
        let sortedInterior = baseOrderRows.sorted { baseOrder == .bottomUp ? $0 > $1 : $0 < $1 }
        return sortedTransition + sortedInterior
    }

    private enum ScanDirection {
        case bottomUp
        case topDown
    }

    /// True when the band still allows another placement of `material`.
    /// On transition rows the current band's cap governs.
    private func canPlace(material: Material, index: Int, context: BandContext, budget: PlacementBudget) -> Bool {
        guard let cap = context.band.densities[material]?.maxPlacements else { return true }
        let count = budget.materialCount(material, band: index)
        return count < cap
    }

    /// Band-local budget of pools, and of puddles, over all liquids: `min(band.maxPools, max(1, (w * bandHeight) / 300))`.
    private func bandPoolLimit(band: CaveBiomeBand, width: Int) -> Int {
        let bandHeight = band.rowRange.count
        return min(band.maxPools, max(1, (width * bandHeight) / 300))
    }

    /// Band-local pitch/oil pocket budget: `min(band.maxPockets, max(2, (w * bandHeight) / 150))`.
    private func bandPocketLimit(band: CaveBiomeBand, width: Int) -> Int {
        let bandHeight = band.rowRange.count
        return min(band.maxPockets, max(2, (width * bandHeight) / 150))
    }

    /// Band-local gold vein budget: `min(band.maxVeins, max(2, (w * bandHeight) / 2000))`.
    private func bandVeinLimit(band: CaveBiomeBand, width: Int) -> Int {
        let bandHeight = band.rowRange.count
        return min(band.maxVeins, max(2, (width * bandHeight) / 2000))
    }

    /// BandContext: per-row biome context.
    struct BandContext {
        let band: CaveBiomeBand
        let adjacentBand: CaveBiomeBand?
        let bandIndex: Int
        let weight: Double
    }

    // MARK: - Placement helpers

    /// Solid border walls around the generated area.
    private func enforceBorders(grid: inout [[Material]], width: Int, height: Int) {
        for gx in 0..<width {
            grid[0][gx] = .solid
            grid[height - 1][gx] = .solid
        }
        for gy in 0..<height {
            grid[gy][0] = .solid
            grid[gy][width - 1] = .solid
        }
    }

    /// True when the cell holds water within the given radius.
    private func hasWater(_ grid: [[Material]], _ gx: Int, _ gy: Int,
                          width: Int, height: Int, radius: Int) -> Bool {
        for dy in -radius...radius {
            for dx in -radius...radius {
                let nx = gx + dx
                let ny = gy + dy
                guard nx >= 0, ny >= 0, nx < width, ny < height else { continue }
                if grid[ny][nx] == .water { return true }
            }
        }
        return false
    }

    /// True when a flammable material (pitch, oil, blood) sits within the radius.
    private func hasFlammable(_ grid: [[Material]], _ gx: Int, _ gy: Int,
                              width: Int, height: Int, radius: Int) -> Bool {
        for dy in -radius...radius {
            for dx in -radius...radius {
                let nx = gx + dx
                let ny = gy + dy
                guard nx >= 0, ny >= 0, nx < width, ny < height else { continue }
                let material = grid[ny][nx]
                if material == .pitch || material == .oil || material == .blood { return true }
            }
        }
        return false
    }

    /// Removes the static terrain tiers that a later carve cut off from all rock,
    /// then the loose material left hanging over open space, so nothing floats
    /// and nothing rains down on the first ticks. Rows ascend from the bottom, so
    /// one pass also clears whatever rested on a removed cell.
    func removeUnsupported(grid: inout [[Material]], width: Int, height: Int) {
        removeFloatingTiers(grid: &grid, width: width, height: height)
        for gy in 1..<height {
            for gx in 0..<width where grid[gy][gx] != .empty {
                if Self.protected.contains(grid[gy][gx]) && grid[gy - 1][gx] == .empty
                    || isLooseTier(grid, gx, gy) {
                    grid[gy][gx] = .empty
                }
            }
        }
    }

    /// True when the cell must survive the connectivity repair.
    func isProtected(_ grid: [[Material]], _ gx: Int, _ gy: Int,
                     width: Int, height: Int) -> Bool {
        let material = grid[gy][gx]
        if Self.protected.contains(material) { return true }
        // The floor under a sand floor or water stays in place.
        if gy + 1 < height {
            let below = grid[gy + 1][gx]
            if below == .sand || below == .water { return true }
        }
        return false
    }

    /// Groups the cells matching a predicate into connected components.
    private func groupCells(of grid: [[Material]], width: Int, height: Int,
                            diagonal: Bool = false,
                            matching predicate: (Int, Int) -> Bool) -> [[(Int, Int)]] {
        var seen = [[Bool]](repeating: [Bool](repeating: false, count: width), count: height)
        var result: [[(Int, Int)]] = []
        let offsets: [(Int, Int)] = diagonal
            ? [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)]
            : [(1, 0), (-1, 0), (0, 1), (0, -1)]
        for sy in 0..<height {
            for sx in 0..<width {
                guard predicate(sx, sy), !seen[sy][sx] else { continue }
                var stack: [(Int, Int)] = [(sx, sy)]
                seen[sy][sx] = true
                var cells: [(Int, Int)] = []
                while let (cx, cy) = stack.popLast() {
                    cells.append((cx, cy))
                    for (dx, dy) in offsets {
                        let nx = cx + dx
                        let ny = cy + dy
                        guard nx >= 0, ny >= 0, nx < width, ny < height else { continue }
                        guard !seen[ny][nx], predicate(nx, ny) else { continue }
                        seen[ny][nx] = true
                        stack.append((nx, ny))
                    }
                }
                result.append(cells)
            }
        }
        return result
    }

    /// Places 1-3 single-cell magic liquid doses buried deep inside the rock.
    /// One dose per band, scanned bottom-up. Respects the magicLiquid density
    /// multiplier and per-band `maxPlacements`. Skips cells inside `footprint`
    /// (the spawn template's maximal footprint), since those cells will be
    /// purged by the template pass and any dose there would be destroyed.
    private func placeMagicLiquid(grid: inout [[Material]], width: Int, height: Int,
                                  originX: Int, originY: Int,
                                  spawn: (Int, Int), goal: (Int, Int),
                                  budget: inout PlacementBudget,
                                  shaftCells: Set<Int>,
                                  vaultCells: Set<Int>,
                                  footprint: Set<Int>) {
        let order = scanOrder(height: height, config: biomeConfig, baseOrder: .bottomUp)
        let target = 1 + Int(hash2(0xA11C, 0x5EED) % 3) // 1...3 doses
        var placed = 0
        for gy in order {
            for margin in [2, 1] {
                guard placed < target else { return }
                guard grid[gy].indices.contains(gy) else { continue }
                let info = bandInfo(for: gy, height: height)
                let mult = effectiveMultiplier(for: .magicLiquid, context: info.context)
                if mult <= 0 {
                    continue
                }
                let div = effectiveDivisor(7, multiplier: mult)
                for gx in 1..<(width - 1) {
                    guard placed < target else { return }
                    guard grid[gy][gx] == .solid else { continue }
                    guard Self.cellDistance((gx, gy), spawn) > Self.safetyRadius,
                          Self.cellDistance((gx, gy), goal) > Self.safetyRadius else { continue }
                    // Density gate via hash divisor.
                    let hsh = hash2(originX + gx * 11, originY + gy * 13)
                    guard hsh % UInt64(div) == 0 else { continue }
                    // Per-band cap.
                    guard canPlace(material: .magicLiquid, index: info.index,
                                   context: info.context, budget: budget) else { continue }
                    // Skip cells inside the spawn template maximal footprint (they
                    // will be purged by the template pass).
                    guard !footprint.contains(gy * width + gx) else { continue }
                    // The dose stays hidden: the surrounding rock is solid for at
                    // least `margin` cells, and the rock below holds the cell the
                    // dose transforms.
                    var buried = true
                    for dy in -margin...margin {
                        for dx in -margin...margin {
                            let nx = gx + dx
                            let ny = gy + dy
                            guard nx >= 0, ny >= 0, nx < width, ny < height else { buried = false; break }
                            if grid[ny][nx] != .solid { buried = false; break }
                        }
                        if !buried { break }
                    }
                    guard buried else { continue }
                    guard gy + 2 < height, grid[gy + 1][gx] == .solid, grid[gy + 2][gx] == .solid else { continue }
                    // Don't place in shaft cells (interior + walls).
                    guard !shaftCells.contains(gy * width + gx) else { continue }
                    // Don't place in sealed vaults.
                    guard !vaultCells.contains(gy * width + gx) else { continue }
                    grid[gy][gx] = .magicLiquid
                    budget.record(material: .magicLiquid, band: info.index)
                    placed += 1
                }
            }
        }
    }

    /// Places gold veins inside the rock and the occasional nugget on a cave floor.
    /// Veins use band-local `maxVeins` and are scanned bottom-up (deep first).
    /// Nuggets respect the gold density multiplier per band.
    private func placeGold(grid: inout [[Material]], width: Int, height: Int,
                           originX: Int, originY: Int, tunnelCells: Set<Int>,
                           spawn: (Int, Int), goal: (Int, Int),
                           budget: inout PlacementBudget,
                           shaftCells: Set<Int>,
                           vaultCells: Set<Int>) {
        // A vein is a group of cells that are buried in rock, so the vein never
        // breaks the surface. The first pass demands solid rock all around the
        // vein (eight neighbours); the fallback accepts the four sides only.
        for diagonals in [true, false] {
            let offsets: [(Int, Int)] = diagonals
                ? [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)]
                : [(1, 0), (-1, 0), (0, 1), (0, -1)]
            let clusters = groupCells(of: grid, width: width, height: height, diagonal: true) { gx, gy in
                guard grid[gy][gx] == .solid else { return false }
                for (dx, dy) in offsets {
                    let nx = gx + dx
                    let ny = gy + dy
                    guard nx >= 0, ny >= 0, nx < width, ny < height else { return false }
                    if grid[ny][nx] != .solid { return false }
                }
                return true
            }
            var placed = false
            for cluster in clusters where cluster.count >= 3 {
                // The vein lives inside one band; use its first cell's band for
                // the local vein limit.
                guard let firstCell = cluster.first else { continue }
                let info = bandInfo(for: firstCell.1, height: height)
                let veinLimit = bandVeinLimit(band: info.context.band, width: width)
                guard budget.veinCount(band: info.index) < veinLimit else { continue }
                let hsh = hash2(originX + firstCell.0 * 41, originY + firstCell.1 * 23)
                let size = min(3 + Int(hsh % 8), cluster.count) // 3...10 cells
                var vein: [(Int, Int)] = []
                for cell in cluster where vein.count < size {
                    guard grid[cell.1][cell.0] == .solid else { continue }
                    guard Self.cellDistance((cell.0, cell.1), spawn) > Self.safetyRadius,
                          Self.cellDistance((cell.0, cell.1), goal) > Self.safetyRadius else { continue }
                    // Density gate via gold multiplier.
                    let goldMult = effectiveMultiplier(for: .gold, context: info.context)
                    guard goldMult > 0 else { continue }
                    let div = effectiveDivisor(5, multiplier: goldMult)
                    guard hsh % UInt64(div) == 0 else { continue }
                    // Per-band cap.
                    guard canPlace(material: .gold, index: info.index,
                                   context: info.context, budget: budget) else { continue }
                    vein.append(cell)
                }
                guard vein.count >= 3 else { continue }
                for (cx, cy) in vein {
                    // Don't place in shaft cells (interior + walls).
                    guard !shaftCells.contains(cy * width + cx) else { continue }
                    // Don't place in sealed vaults.
                    guard !vaultCells.contains(cy * width + cx) else { continue }
                    grid[cy][cx] = .gold
                }
                budget.record(material: .gold, band: info.index)
                placed = true
            }
            if placed { break }
        }

        // Nuggets: single gold cells resting on a cave floor.
        let nuggetOrder = scanOrder(height: height, config: biomeConfig, baseOrder: .topDown)
        for gy in nuggetOrder {
            guard gy > 0, gy < height - 1 else { continue }
            let info = bandInfo(for: gy, height: height)
            for gx in 1..<(width - 1) {
                guard grid[gy][gx] == .empty else { continue }
                guard !tunnelCells.contains(gy * width + gx) else { continue }
                guard grid[gy - 1][gx] == .solid else { continue }
                guard Self.cellDistance((gx, gy), spawn) > Self.safetyRadius,
                      Self.cellDistance((gx, gy), goal) > Self.safetyRadius else { continue }
                let goldMult = effectiveMultiplier(for: .gold, context: info.context)
                guard goldMult > 0 else { continue }
                let div = effectiveDivisor(17, multiplier: goldMult)
                let hsh = hash2(originX + gx * 53, originY + gy * 31)
                guard hsh % UInt64(div) == 0 else { continue }
                // Per-band cap.
                guard canPlace(material: .gold, index: info.index,
                               context: info.context, budget: budget) else { continue }
                // Don't place in shaft cells (interior + walls).
                guard !shaftCells.contains(gy * width + gx) else { continue }
                grid[gy][gx] = .gold
                budget.record(material: .gold, band: info.index)
            }
        }
    }

    /// Places one-cell gunpowder seams in the rock beside pitch and oil pockets.
    /// - Returns: the seam cells, so they can be buried again after carving.
    private func placeGunpowder(grid: inout [[Material]], width: Int, height: Int,
                                originX: Int, originY: Int,
                                spawn: (Int, Int), goal: (Int, Int),
                                budget: inout PlacementBudget,
                                shaftCells: Set<Int>,
                                vaultCells: Set<Int>) -> [(Int, Int)] {
        let limit = max(2, (width * height) / 400)
        let order = scanOrder(height: height, config: biomeConfig, baseOrder: .bottomUp)
        var placed: [(Int, Int)] = []
        var placedCount = 0
        for gy in order {
            guard gy > 0 && gy < height - 1 else { continue }
            let info = bandInfo(for: gy, height: height)
            let mult = effectiveMultiplier(for: .gunpowder, context: info.context)
            for gx in 1..<(width - 1) {
                guard placedCount < limit else { break }
                guard grid[gy][gx] == .solid else { continue }
                guard Self.cellDistance((gx, gy), spawn) > Self.safetyRadius,
                      Self.cellDistance((gx, gy), goal) > Self.safetyRadius else { continue }
                // The seam touches one flammable pocket cell and stays buried in
                // rock on its other three sides.
                var flammableSides = 0
                var openSides = 0
                for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let material = grid[gy + dy][gx + dx]
                    if material == .pitch || material == .oil {
                        flammableSides += 1
                    } else if material != .solid {
                        openSides += 1
                    }
                }
                guard flammableSides == 1, openSides == 0 else { continue }
                // Thin seams only: no orthogonal gunpowder neighbour.
                if grid[gy - 1][gx] == .gunpowder || grid[gy + 1][gx] == .gunpowder
                    || grid[gy][gx - 1] == .gunpowder || grid[gy][gx + 1] == .gunpowder { continue }
                guard mult > 0 else { continue }
                // Global quota.
                guard budget.hasQuota(material: .gunpowder, band: info.index) else { continue }
                // Density gate via hash divisor.
                let div = effectiveDivisor(11, multiplier: mult)
                let hsh = hash2(originX + gx * 71, originY + gy * 53)
                guard hsh % UInt64(div) == 0 else { continue }
                // Per-band cap.
                guard canPlace(material: .gunpowder, index: info.index,
                               context: info.context, budget: budget) else { continue }
                // Don't place in shaft cells (interior + walls).
                guard !shaftCells.contains(gy * width + gx) else { continue }
                // Don't place in sealed vaults.
                guard !vaultCells.contains(gy * width + gx) else { continue }
                grid[gy][gx] = .gunpowder
                budget.consumeQuota(material: .gunpowder, band: info.index)
                budget.record(material: .gunpowder, band: info.index)
                placed.append((gx, gy))
                placedCount += 1
            }
        }
        return placed
    }

    /// Places ice patches in the upper, shallow caves.
    /// Scans top-down. Respects the ice density multiplier and per-band `maxPlacements`.
    private func placeIce(grid: inout [[Material]], width: Int, height: Int,
                          originX: Int, originY: Int, tunnelCells: Set<Int>,
                          spawn: (Int, Int), goal: (Int, Int),
                          budget: inout PlacementBudget,
                          shaftCells: Set<Int>,
                          vaultCells: Set<Int>) {
        let maxPatches = max(2, (width * height) / 800)
        var patchCount = 0
        let order = scanOrder(height: height, config: biomeConfig, baseOrder: .topDown)
        outerIce: for gy in order {
            guard gy > 0, gy < height - 1 else { continue }
            let info = bandInfo(for: gy, height: height)
            let mult = effectiveMultiplier(for: .ice, context: info.context)
            for gx in 1..<(width - 1) {
                if patchCount >= maxPatches { break outerIce }
                guard grid[gy][gx] == .empty else { continue }
                guard !tunnelCells.contains(gy * width + gx) else { continue }
                guard grid[gy - 1][gx] == .solid || grid[gy - 1][gx] == .sand else { continue }
                guard Self.cellDistance((gx, gy), spawn) > Self.safetyRadius,
                      Self.cellDistance((gx, gy), goal) > Self.safetyRadius else { continue }
                guard !hasWater(grid, gx, gy, width: width, height: height, radius: 1) else { continue }
                guard mult > 0 else { continue }
                // Global quota.
                guard budget.hasQuota(material: .ice, band: info.index) else { continue }
                let div = effectiveDivisor(5, multiplier: mult)
                let hsh = hash2(originX + gx * 79, originY + gy * 59)
                guard hsh % UInt64(div) == 0 else { continue }
                // Per-band cap.
                guard canPlace(material: .ice, index: info.index, context: info.context, budget: budget) else { continue }
                let targetSize = 3 + Int(hsh % 6) // 3...8 cells
                var cluster: [(Int, Int)] = [(gx, gy)]
                var frontier: [(Int, Int)] = [(gx, gy)]
                var inCluster = Set<Int>()
                inCluster.insert(gy * width + gx)
                while cluster.count < targetSize, !frontier.isEmpty {
                    let (cx, cy) = frontier.removeFirst()
                    for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                        let nx = cx + dx
                        let ny = cy + dy
                        guard nx >= 1, ny >= 1, nx < width - 1, ny < height - 1 else { continue }
                        let key = ny * width + nx
                        guard grid[ny][nx] == .empty else { continue }
                        guard !tunnelCells.contains(key) else { continue }
                        guard !inCluster.contains(key) else { continue }
                        // Every patch cell rests on rock or on another patch cell.
                        guard grid[ny - 1][nx] == .solid || grid[ny - 1][nx] == .sand
                            || inCluster.contains((ny - 1) * width + nx) else { continue }
                        guard !hasWater(grid, nx, ny, width: width, height: height, radius: 1) else { continue }
                        inCluster.insert(key)
                        cluster.append((nx, ny))
                        frontier.append((nx, ny))
                        if cluster.count >= targetSize { break }
                    }
                }
                guard cluster.count >= 3 else { continue }
                for (cx, cy) in cluster {
                    // Don't place in shaft cells (interior + walls).
                    guard !shaftCells.contains(cy * width + cx) else { continue }
                    // Don't place in sealed vaults.
                    guard !vaultCells.contains(cy * width + cx) else { continue }
                    grid[cy][cx] = .ice
                }
                budget.consumeQuota(material: .ice, band: info.index)
                budget.record(material: .ice, band: info.index)
                patchCount += 1
            }
        }
    }

    /// Places small slime pockets at mid depth.
    /// Respects the slime density multiplier and per-band `maxPlacements`.
    private func placeSlime(grid: inout [[Material]], width: Int, height: Int,
                            originX: Int, originY: Int, tunnelCells: Set<Int>,
                            spawn: (Int, Int), goal: (Int, Int),
                            budget: inout PlacementBudget,
                            shaftCells: Set<Int>,
                            vaultCells: Set<Int>) {
        let maxPockets = max(2, (width * height) / 700)
        var pocketCount = 0
        // Scattered row order: a plain scan would spend each band's quota on its
        // first rows and draw a slime line across the open caverns.
        let rows = (1..<height).map { (hash2(0x51E0, $0), $0) }.sorted { $0 < $1 }.map { $0.1 }
        outerSlime: for gy in rows {
            let info = bandInfo(for: gy, height: height)
            let mult = effectiveMultiplier(for: .slime, context: info.context)
            for gx in 1..<(width - 1) {
                if pocketCount >= maxPockets { break outerSlime }
                guard grid[gy][gx] == .empty, grid[gy - 1][gx] == .solid else { continue }
                guard !tunnelCells.contains(gy * width + gx) else { continue }
                guard Self.cellDistance((gx, gy), spawn) > Self.safetyRadius,
                      Self.cellDistance((gx, gy), goal) > Self.safetyRadius else { continue }
                guard mult > 0 else { continue }
                // Global quota.
                guard budget.hasQuota(material: .slime, band: info.index) else { continue }
                let div = effectiveDivisor(13, multiplier: mult)
                let hsh = hash2(originX + gx * 89, originY + gy * 67)
                guard hsh % UInt64(div) == 0 else { continue }
                // Per-band cap.
                guard canPlace(material: .slime, index: info.index, context: info.context, budget: budget) else { continue }
                let targetSize = 2 + Int(hsh % 5) // 2...6 cells
                var cluster: [(Int, Int)] = [(gx, gy)]
                var frontier: [(Int, Int)] = [(gx, gy)]
                var inCluster = Set<Int>()
                inCluster.insert(gy * width + gx)
                while cluster.count < targetSize, !frontier.isEmpty {
                    let (cx, cy) = frontier.removeFirst()
                    for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                        let nx = cx + dx
                        let ny = cy + dy
                        guard nx >= 1, ny >= 1, nx < width - 1, ny < height - 1 else { continue }
                        let key = ny * width + nx
                        guard grid[ny][nx] == .empty else { continue }
                        guard !tunnelCells.contains(key) else { continue }
                        guard !inCluster.contains(key) else { continue }
                        inCluster.insert(key)
                        cluster.append((nx, ny))
                        frontier.append((nx, ny))
                        if cluster.count >= targetSize { break }
                    }
                }
                guard cluster.count >= 2 else { continue }
                for (cx, cy) in cluster {
                    // Don't place in shaft cells (interior + walls).
                    guard !shaftCells.contains(cy * width + cx) else { continue }
                    // Don't place in sealed vaults.
                    guard !vaultCells.contains(cy * width + cx) else { continue }
                    grid[cy][cx] = .slime
                }
                budget.consumeQuota(material: .slime, band: info.index)
                budget.record(material: .slime, band: info.index)
                pocketCount += 1
            }
        }
    }

    /// Places rare acid pools in sealed pockets carved out of the lower rock.
    /// Respects the acid density multiplier and per-band `maxPlacements`.
    private func placeAcid(grid: inout [[Material]], width: Int, height: Int,
                           originX: Int, originY: Int,
                           spawn: (Int, Int), goal: (Int, Int),
                           budget: inout PlacementBudget,
                           shaftCells: Set<Int>,
                           vaultCells: Set<Int>) {
        let maxPools = max(1, (width * height) / 1800)
        var poolCount = 0
        let order = scanOrder(height: height, config: biomeConfig, baseOrder: .bottomUp)
        outerAcid: for gy in order {
            let info = bandInfo(for: gy, height: height)
            let mult = effectiveMultiplier(for: .acid, context: info.context)
            for gx in 1..<(width - 1) {
                if poolCount >= maxPools { break outerAcid }
                guard mult > 0 else { continue }
                // Global quota.
                guard budget.hasQuota(material: .acid, band: info.index) else { continue }
                let div = effectiveDivisor(17, multiplier: mult)
                let hsh = hash2(originX + gx * 97, originY + gy * 71)
                guard hsh % UInt64(div) == 0 else { continue }
                // Per-band cap.
                guard canPlace(material: .acid, index: info.index, context: info.context, budget: budget) else { continue }
                let size = 2 + Int(hsh % 3) // 2...4 cells
                let shape: [(Int, Int)]
                switch size {
                case 2: shape = [(0, 0), (1, 0)]
                case 3: shape = [(0, 0), (1, 0), (0, 1)]
                default: shape = [(0, 0), (1, 0), (0, 1), (1, 1)]
                }
                let cells = shape.map { (gx + $0.0, gy + $0.1) }
                guard cells.allSatisfy({ $0.0 >= 1 && $0.0 < width - 1 && $0.1 >= 1 && $0.1 < height - 1 }) else { continue }
                // The pocket is carved out of solid rock and stays sealed, so the
                // acid cannot dissolve the cave while it settles.
                guard cells.allSatisfy({ grid[$0.1][$0.0] == .solid }) else { continue }
                var sealed = true
                for (cx, cy) in cells {
                    for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)] {
                        let nx = cx + dx
                        let ny = cy + dy
                        guard nx >= 0, ny >= 0, nx < width, ny < height else { sealed = false; break }
                        if cells.contains(where: { $0.0 == nx && $0.1 == ny }) { continue }
                        if grid[ny][nx] != .solid { sealed = false; break }
                    }
                    if !sealed { break }
                }
                guard sealed else { continue }
                guard cells.allSatisfy({
                    Self.cellDistance($0, spawn) > Self.safetyRadius
                        && Self.cellDistance($0, goal) > Self.safetyRadius
                }) else { continue }
                guard !hasWater(grid, gx, gy, width: width, height: height, radius: 3) else { continue }
                for (cx, cy) in cells {
                    // Don't place in shaft cells (interior + walls).
                    guard !shaftCells.contains(cy * width + cx) else { continue }
                    // Don't place in sealed vaults.
                    guard !vaultCells.contains(cy * width + cx) else { continue }
                    grid[cy][cx] = .acid
                }
                budget.consumeQuota(material: .acid, band: info.index)
                budget.record(material: .acid, band: info.index)
                poolCount += 1
            }
        }
    }

    /// Places rare deep lava pools on a cave floor, walled by solid rock.
    /// - Returns: the lava cells, so the walls can be restored after carving.
    /// Respects the lava density multiplier and per-band `maxPlacements`.
    private func placeLava(grid: inout [[Material]], width: Int, height: Int,
                           originX: Int, originY: Int, tunnelCells: Set<Int>,
                           spawn: (Int, Int), goal: (Int, Int),
                           budget: inout PlacementBudget,
                           shaftCells: Set<Int>,
                           vaultCells: Set<Int>) -> [(Int, Int)] {
        let maxPools = max(1, (width * height) / 2500)
        var poolCount = 0
        var lava: [(Int, Int)] = []
        let order = scanOrder(height: height, config: biomeConfig, baseOrder: .bottomUp)
        outerLava: for gy in order {
            guard gy > 0, gy < height - 1 else { continue }
            let info = bandInfo(for: gy, height: height)
            let mult = effectiveMultiplier(for: .lava, context: info.context)
            for gx in 1..<(width - 1) {
                if poolCount >= maxPools { break outerLava }
                guard mult > 0 else { continue }
                // Global quota.
                guard budget.hasQuota(material: .lava, band: info.index) else { continue }
                let div = effectiveDivisor(5, multiplier: mult)
                let hsh = hash2(originX + gx * 101, originY + gy * 79)
                guard hsh % UInt64(div) == 0 else { continue }
                // Per-band cap.
                guard canPlace(material: .lava, index: info.index, context: info.context, budget: budget) else { continue }
                guard grid[gy][gx] == .empty else { continue }
                guard !tunnelCells.contains(gy * width + gx) else { continue }
                guard grid[gy - 1][gx] == .solid else { continue } // cave floor
                guard Self.cellDistance((gx, gy), spawn) >= Self.lavaRadius,
                      Self.cellDistance((gx, gy), goal) >= Self.lavaRadius else { continue }
                guard !hasWater(grid, gx, gy, width: width, height: height, radius: 1) else { continue }
                // The pool keeps clear of flammable pockets: the lava would set
                // fire in the open cave and ignite them.
                guard !hasFlammable(grid, gx, gy, width: width, height: height, radius: 3) else { continue }
                let targetSize = 3 + Int(hsh % 4) // 3...6 cells
                var cluster: [(Int, Int)] = [(gx, gy)]
                var frontier: [(Int, Int)] = [(gx, gy)]
                var inCluster = Set<Int>()
                inCluster.insert(gy * width + gx)
                while cluster.count < targetSize, !frontier.isEmpty {
                    let (cx, cy) = frontier.removeFirst()
                    for (dx, dy) in [(1, 0), (-1, 0)] {
                        let nx = cx + dx
                        let ny = cy + dy
                        guard nx >= 1, ny >= 1, nx < width - 1, ny < height - 1 else { continue }
                        let key = ny * width + nx
                        guard grid[ny][nx] == .empty else { continue }
                        guard !tunnelCells.contains(key) else { continue }
                        guard !inCluster.contains(key) else { continue }
                        guard grid[ny - 1][nx] == .solid else { continue } // cave floor
                        inCluster.insert(key)
                        cluster.append((nx, ny))
                        frontier.append((nx, ny))
                        if cluster.count >= targetSize { break }
                    }
                }
                guard cluster.count >= 3 else { continue }
                // Wall the pool in on both sides (protect shaft cells).
                for (cx, cy) in cluster {
                    let leftKey = cy * width + (cx - 1)
                    let rightKey = cy * width + (cx + 1)
                    if cx - 1 >= 0 && grid[cy][cx - 1] == .empty && !shaftCells.contains(leftKey) { grid[cy][cx - 1] = .solid }
                    if cx + 1 < width && grid[cy][cx + 1] == .empty && !shaftCells.contains(rightKey) { grid[cy][cx + 1] = .solid }
                }
                for (cx, cy) in cluster {
                    // Don't place in shaft cells (interior + walls).
                    guard !shaftCells.contains(cy * width + cx) else { continue }
                    // Don't place in sealed vaults.
                    guard !vaultCells.contains(cy * width + cx) else { continue }
                    grid[cy][cx] = .lava
                    lava.append((cx, cy))
                }
                budget.consumeQuota(material: .lava, band: info.index)
                budget.record(material: .lava, band: info.index)
                poolCount += 1
            }
        }
        
        return lava
    }

    /// Places small blood pools next to oil pockets.
    /// Respects the blood density multiplier and per-band `maxPlacements`.
    private func placeBlood(grid: inout [[Material]], width: Int, height: Int,
                            originX: Int, originY: Int, tunnelCells: Set<Int>,
                            spawn: (Int, Int), goal: (Int, Int),
                            budget: inout PlacementBudget,
                            shaftCells: Set<Int>,
                            vaultCells: Set<Int>) {
        let maxPools = max(2, (width * height) / 800)
        var poolCount = 0
        let order = scanOrder(height: height, config: biomeConfig, baseOrder: .bottomUp)
        outerBlood: for gy in order {
            guard gy < height - 1 else { continue }
            let info = bandInfo(for: gy, height: height)
            let mult = effectiveMultiplier(for: .blood, context: info.context)
            for gx in 1..<(width - 1) {
                if poolCount >= maxPools { break outerBlood }
                guard mult > 0 else { continue }
                // Global quota.
                guard budget.hasQuota(material: .blood, band: info.index) else { continue }
                let div = effectiveDivisor(11, multiplier: mult)
                let hsh = hash2(originX + gx * 109, originY + gy * 83)
                guard hsh % UInt64(div) == 0 else { continue }
                // Per-band cap.
                guard canPlace(material: .blood, index: info.index, context: info.context, budget: budget) else { continue }
                guard grid[gy][gx] == .empty else { continue }
                guard !tunnelCells.contains(gy * width + gx) else { continue }
                guard Self.cellDistance((gx, gy), spawn) > Self.safetyRadius,
                      Self.cellDistance((gx, gy), goal) > Self.safetyRadius else { continue }
                var nextToOil = false
                for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    if grid[gy + dy][gx + dx] == .oil { nextToOil = true }
                }
                guard nextToOil else { continue }
                let targetSize = 2 + Int(hsh % 3) // 2...4 cells
                var cluster: [(Int, Int)] = [(gx, gy)]
                var frontier: [(Int, Int)] = [(gx, gy)]
                var inCluster = Set<Int>()
                inCluster.insert(gy * width + gx)
                while cluster.count < targetSize, !frontier.isEmpty {
                    let (cx, cy) = frontier.removeFirst()
                    for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                        let nx = cx + dx
                        let ny = cy + dy
                        guard nx >= 1, ny >= 1, nx < width - 1, ny < height - 1 else { continue }
                        let key = ny * width + nx
                        guard grid[ny][nx] == .empty else { continue }
                        guard !tunnelCells.contains(key) else { continue }
                        guard !inCluster.contains(key) else { continue }
                        inCluster.insert(key)
                        cluster.append((nx, ny))
                        frontier.append((nx, ny))
                        if cluster.count >= targetSize { break }
                    }
                }
                guard cluster.count >= 2 else { continue }
                for (cx, cy) in cluster {
                    // Don't place in shaft cells (interior + walls).
                    guard !shaftCells.contains(cy * width + cx) else { continue }
                    // Don't place in sealed vaults.
                    guard !vaultCells.contains(cy * width + cx) else { continue }
                    grid[cy][cx] = .blood
                }
                budget.consumeQuota(material: .blood, band: info.index)
                budget.record(material: .blood, band: info.index)
                poolCount += 1
            }
        }
    }

    // MARK: - Terrain tiers

    /// What a terrain tier cluster needs around it.
    private enum TierSupport {
        /// The material falls: every cluster cell rests on rock or on its own
        /// cluster on all three cells below, like a sand drift.
        case floor
        /// The material stays in place: the first cell has rock on a side.
        case rock
        /// `rock`, and lava within one cell of the first cell.
        case rockBesideLava
    }

    /// Placement of one terrain tier. The bands that receive it, and how densely,
    /// come from their `CaveBiomeBand` densities.
    private struct TierPlacement {
        let material: Material
        let support: TierSupport
        let scan: ScanDirection
        /// Hash divisor at density multiplier 1.
        let divisor: Int
        /// Cells per cluster; a spot with room for fewer than the minimum stays empty.
        let clusterSize: ClosedRange<Int>
        /// The world holds one cluster per this many cells, but never fewer
        /// than `minimumClusters`.
        let cellsPerCluster: Int
        let minimumClusters: Int
    }

    /// Terrain tiers in placement order.
    private static let terrainTiers: [TierPlacement] = [
        TierPlacement(material: .topsoil, support: .floor, scan: .bottomUp, divisor: 9,
                      clusterSize: 2...5, cellsPerCluster: 500, minimumClusters: 3),
        TierPlacement(material: .sandstone, support: .rock, scan: .bottomUp, divisor: 15,
                      clusterSize: 3...7, cellsPerCluster: 1200, minimumClusters: 2),
        TierPlacement(material: .denseRock, support: .rock, scan: .bottomUp, divisor: 20,
                      clusterSize: 4...8, cellsPerCluster: 2000, minimumClusters: 1),
        TierPlacement(material: .volcanicRock, support: .rockBesideLava, scan: .bottomUp, divisor: 12,
                      clusterSize: 3...6, cellsPerCluster: 1500, minimumClusters: 2),
        TierPlacement(material: .permafrost, support: .floor, scan: .topDown, divisor: 14,
                      clusterSize: 2...5, cellsPerCluster: 1000, minimumClusters: 2),
        TierPlacement(material: .coal, support: .floor, scan: .bottomUp, divisor: 16,
                      clusterSize: 2...4, cellsPerCluster: 1200, minimumClusters: 2),
        TierPlacement(material: .wood, support: .rock, scan: .topDown, divisor: 18,
                      clusterSize: 2...4, cellsPerCluster: 1500, minimumClusters: 2),
        TierPlacement(material: .metal, support: .rock, scan: .bottomUp, divisor: 25,
                      clusterSize: 2...3, cellsPerCluster: 3000, minimumClusters: 1),
        TierPlacement(material: .glass, support: .rock, scan: .bottomUp, divisor: 22,
                      clusterSize: 2...3, cellsPerCluster: 2500, minimumClusters: 1),
    ]
    /// Tiers that fall when nothing holds them up.
    private static let fallingTiers = Set(terrainTiers.filter { $0.support == .floor }.map(\.material))
    /// Tiers that stay in place, even with nothing around them.
    private static let staticTiers = Set(terrainTiers.map(\.material)).subtracting(fallingTiers)

    /// Places clusters of one terrain tier in the open cells of the bands that
    /// list it. A cluster keeps to the rows of the band it starts in, and out of
    /// connectors, shafts and vaults.
    private func placeTier(_ tier: TierPlacement, grid: inout [[Material]], width: Int, height: Int,
                           originX: Int, originY: Int, tunnelCells: Set<Int>,
                           spawn: (Int, Int), goal: (Int, Int),
                           budget: inout PlacementBudget,
                           shaftCells: Set<Int>,
                           vaultCells: Set<Int>) {
        let material = tier.material
        let maxClusters = max(tier.minimumClusters, (width * height) / tier.cellsPerCluster)
        var clusterCount = 0
        for gy in scanOrder(height: height, config: biomeConfig, baseOrder: tier.scan) {
            guard gy > 0, gy < height - 1 else { continue }
            let info = bandInfo(for: gy, height: height)
            let multiplier = effectiveMultiplier(for: material, context: info.context)
            guard multiplier > 0 else { continue }
            let divisor = effectiveDivisor(tier.divisor, multiplier: multiplier)
            let rows = info.context.band.rowRange.clamped(to: 1...(height - 2))
            for gx in 1..<(width - 1) {
                let hash = hash2(originX + gx * 109, originY + gy * 83)
                guard hash % UInt64(divisor) == 0 else { continue }
                guard clusterCount < maxClusters,
                      budget.hasQuota(material: material, band: info.index),
                      canPlace(material: material, index: info.index, context: info.context, budget: budget)
                else { break }
                guard Self.cellDistance((gx, gy), spawn) > Self.safetyRadius,
                      Self.cellDistance((gx, gy), goal) > Self.safetyRadius else { continue }

                var inCluster = Set<Int>()
                func accepts(_ column: Int, _ row: Int) -> Bool {
                    let key = row * width + column
                    guard grid[row][column] == .empty, !inCluster.contains(key), !tunnelCells.contains(key),
                          !shaftCells.contains(key), !vaultCells.contains(key) else { return false }
                    guard tier.support == .floor else { return true }
                    return (column - 1...column + 1).allSatisfy {
                        grid[row - 1][$0] == .solid || inCluster.contains((row - 1) * width + $0)
                    }
                }
                guard accepts(gx, gy) else { continue }
                if tier.support != .floor {
                    guard touchesRock(grid, gx, gy, width: width, height: height) else { continue }
                }
                if tier.support == .rockBesideLava {
                    guard (gy - 1...gy + 1).contains(where: { row in
                        grid[row][(gx - 1)...(gx + 1)].contains(.lava)
                    }) else { continue }
                }

                let targetSize = tier.clusterSize.lowerBound + Int(hash % UInt64(tier.clusterSize.count))
                var cluster = [(gx, gy)]
                inCluster.insert(gy * width + gx)
                var next = 0
                while cluster.count < targetSize, next < cluster.count {
                    let (cx, cy) = cluster[next]
                    next += 1
                    for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] where cluster.count < targetSize {
                        let nx = cx + dx
                        let ny = cy + dy
                        guard nx >= 1, nx < width - 1, rows.contains(ny), accepts(nx, ny) else { continue }
                        inCluster.insert(ny * width + nx)
                        cluster.append((nx, ny))
                    }
                }
                guard cluster.count >= tier.clusterSize.lowerBound else { continue }
                for (cx, cy) in cluster { grid[cy][cx] = material }
                budget.consumeQuota(material: material, band: info.index)
                budget.record(material: material, band: info.index)
                clusterCount += 1
            }
        }
    }

    /// True when a cell above, below or beside this one is rock: the cave's own
    /// or the wall of the boss arena.
    private func touchesRock(_ grid: [[Material]], _ gx: Int, _ gy: Int, width: Int, height: Int) -> Bool {
        [(1, 0), (-1, 0), (0, 1), (0, -1)].contains { dx, dy in
            let column = gx + dx
            let row = gy + dy
            guard column >= 0, row >= 0, column < width, row < height else { return false }
            return grid[row][column] == .solid || grid[row][column] == .sanctuaryWall
        }
    }

    /// Clears every piece of a static tier that a later carve cut off from all
    /// rock, so none floats in a cavern. A piece that borders a liquid turns into
    /// rock instead, so that no pool drains.
    private func removeFloatingTiers(grid: inout [[Material]], width: Int, height: Int) {
        let pieces = groupCells(of: grid, width: width, height: height) { [grid] gx, gy in
            Self.staticTiers.contains(grid[gy][gx])
        }
        for piece in pieces {
            guard !piece.contains(where: { touchesRock(grid, $0.0, $0.1, width: width, height: height) })
            else { continue }
            let holdsLiquid = piece.contains { gx, gy in
                [(1, 0), (-1, 0), (0, 1), (0, -1)].contains { dx, dy in
                    grid[gy + dy][gx + dx].properties.phase == .liquid
                }
            }
            for (gx, gy) in piece { grid[gy][gx] = holdsLiquid ? .solid : .empty }
        }
    }

    /// True when a falling tier cell could drop or slide: it rests on a
    /// material that carries it on fewer than all three cells below.
    private func isLooseTier(_ grid: [[Material]], _ gx: Int, _ gy: Int) -> Bool {
        guard Self.fallingTiers.contains(grid[gy][gx]) else { return false }
        return grid[gy - 1][(gx - 1)...(gx + 1)].contains {
            let phase = $0.properties.phase
            return phase != .static && phase != .powder
        }
    }

    // MARK: - Connectivity

    /// True when open space connects two grid positions.
    private func emptyPathExists(grid: [[Material]], width: Int, height: Int,
                                 from start: (Int, Int), to goal: (Int, Int)) -> Bool {
        guard grid[start.1][start.0] == .empty, grid[goal.1][goal.0] == .empty else { return false }
        var visited = Set<Int>()
        visited.insert(start.1 * width + start.0)
        var queue: [Int] = [start.1 * width + start.0]
        var head = 0
        while head < queue.count {
            let key = queue[head]
            head += 1
            if key == goal.1 * width + goal.0 { return true }
            let cx = key % width
            let cy = key / width
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let nx = cx + dx
                let ny = cy + dy
                guard nx >= 0, ny >= 0, nx < width, ny < height else { continue }
                let nkey = ny * width + nx
                guard !visited.contains(nkey) else { continue }
                guard grid[ny][nx] == .empty else { continue }
                visited.insert(nkey)
                queue.append(nkey)
            }
        }
        return false
    }

    /// Carves tunnels from every isolated pocket back to the main cave.
    /// - Parameter protectedCells: Set of cell indices that must not be carved through
    ///   (e.g., shaft interior + wall ring).
    /// - Parameter tunnelWidth: Width of the carved tunnel in cells.
    /// - Parameter tunnelHeight: Height of the carved tunnel in cells.
    private func repairConnectivity(grid: inout [[Material]], width: Int, height: Int,
                                    protectedCells: Set<Int> = [],
                                    tunnelWidth: Int,
                                    tunnelHeight: Int) {
        let empties = groupCells(of: grid, width: width, height: height) { gx, gy in grid[gy][gx] == .empty }
        guard !empties.isEmpty else { return }
        var mainIndex = 0
        for index in empties.indices where empties[index].count > empties[mainIndex].count {
            mainIndex = index
        }
        var main = Set(empties[mainIndex].map { $0.1 * width + $0.0 })
        for (index, pocket) in empties.enumerated() where index != mainIndex {
            guard let path = searchPath(from: pocket, to: main, grid: grid,
                                        width: width, height: height, allowProtected: false)
                ?? searchPath(from: pocket, to: main, grid: grid,
                              width: width, height: height, allowProtected: true) else {
                continue
            }
            for (cx, cy) in path {
                // Carve a tunnelWidth × tunnelHeight block anchored at (cx, cy).
                for dx in 0..<tunnelWidth {
                    for dy in 0..<tunnelHeight {
                        let nx = cx + dx
                        let ny = cy + dy
                        // Respect border walls (1-cell margin) and grid bounds.
                        guard nx > 0, nx < width - 1, ny > 0, ny < height - 1 else { continue }
                        let key = ny * width + nx
                        if !protectedCells.contains(key)
                           && !isProtected(grid, nx, ny, width: width, height: height) {
                            grid[ny][nx] = .empty
                            main.insert(key)
                        }
                    }
                }
            }
        }
    }

    /// Breadth-first search from a pocket to the main cave.
    private func searchPath(from pocket: [(Int, Int)], to main: Set<Int>,
                            grid: [[Material]], width: Int, height: Int,
                            allowProtected: Bool, blockedCells: Set<Int> = []) -> [(Int, Int)]? {
        var parent: [Int: Int] = [:]
        var visited = Set<Int>()
        var queue: [Int] = []
        for (cx, cy) in pocket {
            let key = cy * width + cx
            if visited.insert(key).inserted { queue.append(key) }
        }
        var head = 0
        var target: Int?
        while head < queue.count {
            let key = queue[head]
            head += 1
            if main.contains(key) {
                target = key
                break
            }
            let cx = key % width
            let cy = key / width
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let nx = cx + dx
                let ny = cy + dy
                // The border wall stays intact, so tunnels route through the cave.
                guard nx > 0, ny > 0, nx < width - 1, ny < height - 1 else { continue }
                let nkey = ny * width + nx
                guard !visited.contains(nkey) else { continue }
                if !allowProtected, isProtected(grid, nx, ny, width: width, height: height) { continue }
                if blockedCells.contains(nkey) { continue }
                visited.insert(nkey)
                parent[nkey] = key
                queue.append(nkey)
            }
        }
        guard let target else { return nil }
        var path: [(Int, Int)] = []
        var current = target
        while true {
            path.append((current % width, current / width))
            guard let previous = parent[current] else { break }
            current = previous
        }
        return path.reversed()
    }

    /// Carves a direct L-shaped route between two grid positions.
    /// - Parameter tunnelWidth: Width of the carved tunnel in cells.
    /// - Parameter tunnelHeight: Height of the carved tunnel in cells.
    private func carveDirectRoute(grid: inout [[Material]], width: Int, height: Int,
                                  from start: (Int, Int), to goal: (Int, Int),
                                  protectedCells: Set<Int> = [],
                                  tunnelWidth: Int,
                                  tunnelHeight: Int) {
        var x = start.0
        var y = start.1
        // Horizontal segment
        while x != goal.0 {
            // Carve tunnelWidth × tunnelHeight block at (x, y)
            for dx in 0..<tunnelWidth {
                for dy in 0..<tunnelHeight {
                    let nx = x + dx
                    let ny = y + dy
                    guard nx > 0, nx < width - 1, ny > 0, ny < height - 1 else { continue }
                    let key = ny * width + nx
                    if !protectedCells.contains(key)
                       && !isProtected(grid, nx, ny, width: width, height: height) {
                        grid[ny][nx] = .empty
                    }
                }
            }
            x += (goal.0 > x) ? 1 : -1
        }
        // Vertical segment
        while y != goal.1 {
            // Carve tunnelWidth × tunnelHeight block at (x, y)
            for dx in 0..<tunnelWidth {
                for dy in 0..<tunnelHeight {
                    let nx = x + dx
                    let ny = y + dy
                    guard nx > 0, nx < width - 1, ny > 0, ny < height - 1 else { continue }
                    let key = ny * width + nx
                    if !protectedCells.contains(key)
                       && !isProtected(grid, nx, ny, width: width, height: height) {
                        grid[ny][nx] = .empty
                    }
                }
            }
            y += (goal.1 > y) ? 1 : -1
        }
        // Goal cell
        for dx in 0..<tunnelWidth {
            for dy in 0..<tunnelHeight {
                let nx = x + dx
                let ny = y + dy
                guard nx > 0, nx < width - 1, ny > 0, ny < height - 1 else { continue }
                let key = ny * width + nx
                if !protectedCells.contains(key)
                   && !isProtected(grid, nx, ny, width: width, height: height) {
                    grid[ny][nx] = .empty
                }
            }
        }
    }

    /// Carves a 2-cell-wide L-shaped route from spawn to goal (template case).
    /// Matches the test model: horizontal segment carves cells at (x, y) and
    /// (x, y+1); vertical segment carves cells at (x, y) and (x+1, y).
    /// Skips protected materials so as not to breach walls.
    private func carveTemplateSpawnRoute(grid: inout [[Material]], width: Int, height: Int,
                                          from spawn: (Int, Int), to goal: (Int, Int)) {
        var x = spawn.0
        var y = spawn.1
        // Horizontal segment: carve (x, y) and (x, y+1) at each step.
        while x != goal.0 {
            if y > 0 && y < height - 1 && x >= 0 && x < width {
                if !isProtected(grid, x, y, width: width, height: height) {
                    grid[y][x] = .empty
                }
            }
            if y + 1 > 0 && y + 1 < height - 1 && x >= 0 && x < width {
                if !isProtected(grid, x, y + 1, width: width, height: height) {
                    grid[y + 1][x] = .empty
                }
            }
            x += (goal.0 > x) ? 1 : -1
        }
        // Vertical segment: carve (x, y) and (x+1, y) at each step.
        while y != goal.1 {
            if y > 0 && y < height - 1 && x >= 0 && x < width {
                if !isProtected(grid, x, y, width: width, height: height) {
                    grid[y][x] = .empty
                }
            }
            if x + 1 > 0 && x + 1 < width - 1 && y >= 0 && y < height {
                if !isProtected(grid, x + 1, y, width: width, height: height) {
                    grid[y][x + 1] = .empty
                }
            }
            y += (goal.1 > y) ? 1 : -1
        }
    }

    /// Carves a guaranteed-connected route between two points using BFS pathfinding.
    /// Finds a path through empty cells avoiding protected cells,
    /// then carves a tunnel along that path. Used as final safety net for connectivity.
    private func carveConnectedRoute(grid: inout [[Material]], width: Int, height: Int,
                                      from start: (Int, Int), to goal: (Int, Int),
                                      protectedCells: Set<Int> = [],
                                      tunnelWidth: Int,
                                      tunnelHeight: Int) {
        let goalKey = goal.1 * width + goal.0
        // Find a path that avoids protected cells entirely so the carved tunnel
        // has no gaps that break connectivity.
        let blocked = protectedCells
        if let path = searchPath(from: [start], to: Set([goalKey]), grid: grid,
                                 width: width, height: height,
                                 allowProtected: false, blockedCells: blocked) {
            // Carve tunnel along path
            for (cx, cy) in path {
                for dx in 0..<tunnelWidth {
                    for dy in 0..<tunnelHeight {
                        let nx = cx + dx
                        let ny = cy + dy
                        guard nx > 0, nx < width - 1, ny > 0, ny < height - 1 else { continue }
                        let key = ny * width + nx
                        if !protectedCells.contains(key)
                           && !isProtected(grid, nx, ny, width: width, height: height) {
                            grid[ny][nx] = .empty
                        }
                    }
                }
            }
            return
        }
        // Fallback: direct L-shape if BFS fails
        var x = start.0
        var y = start.1
        while x != goal.0 {
            for dx in 0..<tunnelWidth {
                for dy in 0..<tunnelHeight {
                    let nx = x + dx
                    let ny = y + dy
                    guard nx > 0, nx < width - 1, ny > 0, ny < height - 1 else { continue }
                    grid[ny][nx] = .empty
                }
            }
            x += (goal.0 > x) ? 1 : -1
        }
        while y != goal.1 {
            for dx in 0..<tunnelWidth {
                for dy in 0..<tunnelHeight {
                    let nx = x + dx
                    let ny = y + dy
                    guard nx > 0, nx < width - 1, ny > 0, ny < height - 1 else { continue }
                    grid[ny][nx] = .empty
                }
            }
            y += (goal.1 > y) ? 1 : -1
        }
    }

    /// Restores the containment of the placed hazards after the tunnels are carved.
    private func sealHazards(grid: inout [[Material]], width: Int, height: Int,
                             lavaCells: [(Int, Int)], gunpowderCells: [(Int, Int)],
                             shaftCells: Set<Int>) {
        // Lava pools keep solid rock on both sides (protect shaft cells). The
        // template pass may have removed a placed pool, so only cells that still
        // hold lava are walled.
        for (cx, cy) in lavaCells where grid[cy][cx] == .lava {
            let leftKey = cy * width + (cx - 1)
            let rightKey = cy * width + (cx + 1)
            if cx - 1 >= 0 && grid[cy][cx - 1] == .empty && !shaftCells.contains(leftKey) { grid[cy][cx - 1] = .solid }
            if cx + 1 < width && grid[cy][cx + 1] == .empty && !shaftCells.contains(rightKey) { grid[cy][cx + 1] = .solid }
        }
        // A gunpowder seam that a tunnel exposed turns back into rock.
        for (cx, cy) in gunpowderCells {
            guard grid[cy][cx] == .gunpowder else { continue }
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                if grid[cy + dy][cx + dx] == .empty {
                    grid[cy][cx] = .solid
                    break
                }
            }
        }
    }

    /// Leaves no lava with an open or loose cell beside or below it, or with
    /// gunpowder or permafrost that it or its flames touch: that cell becomes
    /// rock, or the lava itself when a `keepEmpty` cell must stay. Lava lights
    /// a flame in every open cell around it. When the new walls would close
    /// a way that `keepsRoutes` reports, every leaking lava cell becomes rock
    /// instead and no wall is added.
    /// - Returns: True when that fallback was used.
    @discardableResult
    func containLava(grid: inout [[Material]], width: Int, height: Int, keepEmpty: Set<Int>,
                     keepsRoutes: (_ before: [[Material]], _ after: [[Material]]) -> Bool = { _, _ in true }) -> Bool {
        let before = grid
        var filledOpenCell = false
        for gy in 0..<height {
            for gx in 0..<width where grid[gy][gx] == .lava {
                let leaks = lavaLeaks(grid, gx, gy, width: width, height: height)
                if leaks.contains(where: { keepEmpty.contains($0.1 * width + $0.0) }) {
                    grid[gy][gx] = .solid
                    continue
                }
                for (x, y) in leaks {
                    if grid[y][x] == .empty { filledOpenCell = true }
                    grid[y][x] = .solid
                }
            }
        }
        guard filledOpenCell, !keepsRoutes(before, grid) else { return false }
        grid = before
        for gy in 0..<height {
            for gx in 0..<width where grid[gy][gx] == .lava
                && !lavaLeaks(grid, gx, gy, width: width, height: height).isEmpty {
                grid[gy][gx] = .solid
            }
        }
        return true
    }

    /// The neighbours of a lava cell that let it out, and the gunpowder and
    /// permafrost that it, or a flame in an open cell above or diagonal to it,
    /// touches from any of the 8 sides.
    private func lavaLeaks(_ grid: [[Material]], _ gx: Int, _ gy: Int, width: Int, height: Int) -> [(Int, Int)] {
        var leaks: [(Int, Int)] = []
        func around(_ cx: Int, _ cy: Int, _ visit: (Int, Int) -> Void) {
            for y in max(0, cy - 1)...min(height - 1, cy + 1) {
                for x in max(0, cx - 1)...min(width - 1, cx + 1) where x != cx || y != cy { visit(x, y) }
            }
        }
        func reactsToHeat(_ x: Int, _ y: Int) -> Bool { grid[y][x] == .gunpowder || grid[y][x] == .permafrost }
        around(gx, gy) { x, y in
            let neighbour = grid[y][x]
            let besideOrBelow = y == gy || (x == gx && y == gy - 1)
            if reactsToHeat(x, y) || (besideOrBelow && neighbour != .lava && !holdsLava(neighbour)) {
                leaks.append((x, y))
            } else if neighbour == .empty {
                around(x, y) { flameX, flameY in
                    if reactsToHeat(flameX, flameY) { leaks.append((flameX, flameY)) }
                }
            }
        }
        return leaks
    }

    /// Static rock or built material that neither burns nor melts.
    private func holdsLava(_ material: Material) -> Bool {
        let properties = material.properties
        return properties.phase == .static && !properties.isFlammable && properties.thermal.warming == nil
    }

    /// Clears dangerous material from the spawn and goal safety margin.
    private func applySafetyMargin(grid: inout [[Material]], width: Int, height: Int,
                                   spawn: (Int, Int), goal: (Int, Int)) {
        for gy in 0..<height {
            for gx in 0..<width {
                let material = grid[gy][gx]
                guard Self.dangerous.contains(material) else { continue }
                let limit = material == .lava ? Self.lavaRadius - 1 : Self.safetyRadius
                let nearSpawn = Self.cellDistance((gx, gy), spawn) <= limit
                let nearGoal = Self.cellDistance((gx, gy), goal) <= limit
                guard nearSpawn || nearGoal else { continue }
                switch material {
                case .gunpowder, .magicLiquid:
                    grid[gy][gx] = .solid
                default:
                    grid[gy][gx] = .empty
                }
            }
        }
    }

    // MARK: - Stamping

    public func stamp(into simulation: inout Simulation, tick: UInt64) throws {
        let world = generate()

        var targetTick = tick
        if targetTick <= simulation.snapshot.tick {
            let (next, overflow) = simulation.snapshot.tick.addingReportingOverflow(1)
            guard !overflow else { throw SimulationError.tickOverflow }
            targetTick = next
        }

        // Enqueue in deterministic order, chunked into batches of 512 so no
        // giant intermediate command array is retained.
        let sortedPositions = world.cells.keys.sorted {
            $0.y == $1.y ? $0.x < $1.x : $0.y < $1.y
        }

        var batch: [CellPosition] = []
        batch.reserveCapacity(512)
        for position in sortedPositions {
            batch.append(position)
            if batch.count >= 512 {
                for p in batch {
                    try simulation.enqueue(SimulationCommand(
                        tick: targetTick, position: p, material: world.cells[p]!))
                }
                batch.removeAll(keepingCapacity: true)
            }
        }
        for p in batch {
            try simulation.enqueue(SimulationCommand(
                tick: targetTick, position: p, material: world.cells[p]!))
        }
    }
}
