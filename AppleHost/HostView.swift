import Combine
import GamePresentation
import MetalKit
import SimulationCore
import SwiftUI

/// Full-screen world map overlay rendered via SwiftUI Canvas.
struct WorldMapView: View {
    let map: WorldMap
    let playerWorldPos: CellPosition?

    var body: some View {
        GeometryReader { geo in
            let mapWidth = map.mapWidth
            let mapHeight = map.mapHeight
            let scaleX = geo.size.width / CGFloat(mapWidth)
            let scaleY = geo.size.height / CGFloat(mapHeight)
            let scale = min(scaleX, scaleY)
            let cellW = max(scale, 1)
            let cellH = max(scale, 1)
            let drawW = cellW * CGFloat(mapWidth)
            let drawH = cellH * CGFloat(mapHeight)
            let offsetX = (geo.size.width - drawW) / 2
            let offsetY = (geo.size.height - drawH) / 2

            Canvas { context, size in
                // Dark backdrop
                context.fill(
                    Path(CGRect(origin: .zero, size: size)),
                    with: .color(Color(red: 10/255, green: 10/255, blue: 20/255, opacity: 0.96))
                )

                // Map border
                let borderRect = CGRect(
                    x: offsetX - 2, y: offsetY - 2,
                    width: drawW + 4, height: drawH + 4
                )
                context.stroke(
                    Path(borderRect),
                    with: .color(Color(white: 0.63, opacity: 1.0)),
                    lineWidth: 2
                )

                // Draw each explored map cell
                for my in 0..<mapHeight {
                    for mx in 0..<mapWidth {
                        let explored = map.isRevealed(mx: mx, my: my)
                        let rect = CGRect(
                            x: offsetX + CGFloat(mx) * cellW,
                            y: offsetY + CGFloat(my) * cellH,
                            width: cellW,
                            height: cellH
                        )

                        if explored {
                            let color = mapCellColor(map: map, mx: mx, my: my)
                            context.fill(
                                Path(rect),
                                with: .color(color)
                            )
                        } else {
                            // Fog
                            context.fill(
                                Path(rect),
                                with: .color(Color(red: 5/255, green: 5/255, blue: 10/255, opacity: 1.0))
                            )
                        }

                        // POI marker on explored cells
                        if explored {
                            let flags = map.poi(mx: mx, my: my)
                            if flags != 0 {
                                let dotSize = max(cellW / 3, 2)
                                let dotX = offsetX + CGFloat(mx) * cellW + (cellW - dotSize) / 2
                                let dotY = offsetY + CGFloat(my) * cellH + (cellH - dotSize) / 2
                                let dotColor = poiColor(flags: flags)
                                context.fill(
                                    Path(CGRect(x: dotX, y: dotY, width: dotSize, height: dotSize)),
                                    with: .color(dotColor)
                                )
                            }
                        }

                        // Biome boundary line (horizontal segment across explored cells in this row)
                        if my > 0, map.isBiomeBoundaryRow(my: my) {
                            var runStart: Int?
                            for mx in 0..<mapWidth {
                                if map.isRevealed(mx: mx, my: my) {
                                    if runStart == nil { runStart = mx }
                                } else if let start = runStart {
                                    let lineX = offsetX + CGFloat(start) * cellW
                                    let lineY = offsetY + CGFloat(my) * cellH - 1
                                    let lineW = CGFloat(mx - start) * cellW
                                    context.fill(
                                        Path(CGRect(x: lineX, y: lineY, width: lineW, height: 1)),
                                        with: .color(Color(white: 0.7, opacity: 1.0))
                                    )
                                    runStart = nil
                                }
                            }
                            if let start = runStart {
                                let lineX = offsetX + CGFloat(start) * cellW
                                let lineY = offsetY + CGFloat(my) * cellH - 1
                                let lineW = CGFloat(mapWidth - start) * cellW
                                context.fill(
                                    Path(CGRect(x: lineX, y: lineY, width: lineW, height: 1)),
                                    with: .color(Color(white: 0.7, opacity: 1.0))
                                )
                            }
                        }
                    }
                }

                // Character marker
                if let pos = playerWorldPos {
                    let charMapX = map.mapX(forWorldX: pos.x)
                    let charMapY = map.mapY(forWorldY: pos.y)
                    if charMapX >= 0, charMapX < mapWidth, charMapY >= 0, charMapY < mapHeight {
                        let charRect = CGRect(
                            x: offsetX + CGFloat(charMapX) * cellW + cellW / 4,
                            y: offsetY + CGFloat(charMapY) * cellH + cellH / 4,
                            width: max(cellW / 2, 1),
                            height: max(cellH / 2, 1)
                        )
                        context.fill(
                            Path(charRect),
                            with: .color(Color(red: 0, green: 1, blue: 0.5, opacity: 1.0))
                        )
                    }
                }
            }
            .ignoresSafeArea()
        }
    }

    private func mapCellColor(map: WorldMap, mx: Int, my: Int) -> Color {
        let flags = map.poi(mx: mx, my: my)
        if flags & WorldMap.POI.gold.rawValue != 0 { return Color(red: 1.0, green: 0.85, blue: 0.0) }
        if flags & WorldMap.POI.magicLiquid.rawValue != 0 { return Color(red: 0.0, green: 0.8, blue: 1.0) }
        if flags & WorldMap.POI.sanctuaryWall.rawValue != 0 { return Color.yellow }
        if flags & WorldMap.POI.spawnPad.rawValue != 0 { return Color.orange }
        return Color(red: 200/255, green: 180/255, blue: 120/255, opacity: 1.0)
    }

    private func poiColor(flags: UInt8) -> Color {
        if flags & WorldMap.POI.gold.rawValue != 0 { return Color(red: 1.0, green: 0.85, blue: 0.0) }
        if flags & WorldMap.POI.magicLiquid.rawValue != 0 { return Color(red: 0.0, green: 0.8, blue: 1.0) }
        if flags & WorldMap.POI.sanctuaryWall.rawValue != 0 { return Color.yellow }
        if flags & WorldMap.POI.spawnPad.rawValue != 0 { return Color.orange }
        return .white
    }
}

struct HostView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var model = GameModel()
    @State private var showingDiagnostics = false
    @State private var showingHelp = false
    @State private var isHUDVisible = true
    private let timer = Timer.publish(every: 1.0 / 60, on: .main, in: .common).autoconnect()
    private let device = MTLCreateSystemDefaultDevice()

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
    }

    var body: some View {
        GeometryReader { geometry in
        ZStack(alignment: .topLeading) {
            if let device, let snapshot = model.snapshot {
                MetalSurface(
                    device: device,
                    snapshot: snapshot,
                    character: model.character ?? FixtureCharacter(),
                    creatures: model.creatures,
                    worldBounds: model.worldBounds,
                    onFPS: { model.framesPerSecond = $0 },
                    onRenderedChunks: { model.renderedChunks = $0 },
                    onError: { model.errorMessage = $0 },
                    onViewport: { model.setViewport($0) },
                    onPaint: { model.paint($0) },
                    onAim: { model.setCastAim($0) },
                    onHover: { model.setHover($0) },
                    onCastChanged: { casting in
                        if casting { model.startCasting() } else { model.stopCasting() }
                    },
                    onPaintHeld: { held, cell in
                        model.setPaintHeld(held, cell: cell)
                        if held { model.updatePaintHeldCell(cell) }
                    },
                    onCastHeld: { held in model.setCastHeld(held) },
                    onCycleWandMaterial: { direction in model.cycleWandMaterial(direction) },
                    onCycleWandSlot: { direction in model.cycleWandSlot(direction) },
                    onToggleCraftingGrid: { model.toggleCraftingGrid() },
                    onCollectFluid: { model.collectFluid() },
                    onPourFluid: { model.pourFluid() },
                    onThrowFlask: { model.throwFlask() },
                    onKeyboard: { model.setKeyboard($0) },
                    onInputReset: { model.resetClock() },
                    onRestart: { model.restart() },
                    onNewRun: { model.newRun() },
                    onCycleMaterial: { model.cycleWandMaterial($0 ? 1 : -1) },
                    onToggleHUD: { isHUDVisible.toggle() },
                    onToggleWorldMap: { model.showWorldMap.toggle() },
                    onBrushRadiusChanged: { delta in
                        model.setBrushRadius(model.brushRadius + delta)
                    },
                    onRasterizeTime: { model.recordRasterizeTime($0) },
                    onLightMapTime: { model.recordLightMapTime($0) },
                    onFrameTime: { model.recordFrameInterval($0) },
                )
                .id(model.renderGeneration)
                .ignoresSafeArea()
            } else {
                Color(red: 0.06, green: 0.08, blue: 0.12).ignoresSafeArea()
            }

            if model.showWorldMap, let worldMap = model.worldMap {
                WorldMapView(map: worldMap,
                             playerWorldPos: model.character?.position)
                .ignoresSafeArea()
            }

            if isHUDVisible {
            HUDScrollViewport(width: geometry.size.width, height: geometry.size.height,
                              bottomReserved: hudBottomReserved) {
            VStack(alignment: .leading, spacing: 5) {
                if geometry.size.width < 400 || geometry.size.height < 400 {
                    Text("Scroll for controls ↓")
                }
                Text("NOIRPX  v\(version)").fontWeight(.bold)
                Text("CAVE RUN").fontWeight(.bold)

                // Read all run state from GameModel's published properties (front buffer)
                let bundle = model.currentBundle
                let character = model.character
                let snapshot = model.snapshot
                let depth = (character != nil) ? model.worldSpawnY - character!.position.y : 0

                VStack(alignment: .leading, spacing: 5) {
                    Text("A/D or ←/→ move • Space/↑ jump")
                    Text("Drag paints material • [ ] cycle material")
                    Text("R restart • N new run")
                }
                Text("Seed \(model.seed)")
                Text("Size \(model.worldSize.0)×\(model.worldSize.1)")
                if let character = model.character {
                    Text("Pos (\(character.position.x), \(character.position.y))")
                }
                Text("Tick \(model.snapshot?.tick ?? 0)")
                Text("Depth \(depth)")
                Text("Gold \(model.runGold)")
                if model.outcome == .died {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("RUN ENDED — DIED")
                            .foregroundStyle(.red)
                            .fontWeight(.bold)
                        Text("Level \(model.level) • \(model.biomeName)")
                        Text("Depth \(depth)")
                        Text("Gold \(model.runGold)")
                        Text("Time \(formatPlayTime(model.playTimeTicks))")
                        Text("Kills \(model.runKills)")
                        Text("Cause: \(model.causeOfDeath ?? "unknown")")
                        Text("Session Best: Level \(model.sessionBestLevel) / Depth \(model.sessionBestDepth)")
                            .fontWeight(.bold)
                    }
                } else {
                    Text("Descend the shaft.")
                }

                HUDControls(selected: model.selectedMaterial,
                            restart: { model.restart() }, newRun: { model.newRun() },
                            diagnostics: { model.resetClock(); showingDiagnostics = true },
                            help: { model.resetClock(); showingHelp = true },
                            select: { model.selectedMaterial = $0 },
                            discoveredMaterials: model.materialDiscovery.selectable,
                            onToggleSpellCrafting: { model.toggleCraftingGrid() },
                            showSpellCrafting: model.showCraftingGrid,
                            showSpellCraftingAllowed: model.isCraftingAllowed,
                            wand: model.activeWand,
                            manaPool: model.manaPool,
                            onCycleWandSlot: { direction in model.cycleWandSlot(direction) },
                            health: model.health,
                            maxHealth: model.maxHealth,
                            energy: model.levitationEnergy,
                            maxEnergy: FixtureCharacter.maxLevitationEnergy,
                            flaskContents: model.flaskContents,
                            flaskCapacity: model.flaskCapacity,
                            onCollectFluid: { model.collectFluid() },
                            onPourFluid: { model.pourFluid() },
                            onThrowFlask: { model.throwFlask() })
                Text("Paint: drag; keys 1–9, 0 (discovered materials)")
                Text("Wand: \(model.selectedMaterial.wandName)\(model.isCasting ? " (casting)" : "")")
                if model.brushRadius > 1 {
                    Text("Brush radius: \(model.brushRadius)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                // Spell crafting HUD (only presented in safe zones)
                if model.showCraftingGrid && model.isCraftingAllowed {
                    CraftingHUD(
                        grid: $model.craftingGrid,
                        registry: .standard,
                        onCraft: { model.tryCraft() },
                        onClose: { model.hideCraftingGrid() }
                    )
                }
                if let device {
                    Text("FPS: \(model.framesPerSecond, specifier: "%.1f")  Chunks: \(model.renderedChunks ?? 0)")
                } else {
                    Text("Metal is unavailable on this device.").foregroundStyle(.red)
                }
                if let error = model.errorMessage {
                    Text(error).foregroundStyle(.red)
                }
            }
            .font(.system(.caption, design: .monospaced))
            .foregroundStyle(.white)
            }
            }
            #if os(iOS)
            VStack {
                Spacer()
                HStack {
                    controlButton("Left", symbol: "chevron.left", control: .left)
                    controlButton("Right", symbol: "chevron.right", control: .right)
                    Spacer()
                    controlButton("Jump", symbol: "arrow.up", control: .jump)
                    cycleMaterialButton
                    Button(action: { isHUDVisible.toggle() }) {
                        Image(systemName: isHUDVisible ? "eye" : "eye.slash")
                            .font(.title2.bold())
                            .frame(width: 64, height: 64)
                            .foregroundStyle(.white)
                            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .accessibilityLabel(isHUDVisible ? "Hide HUD" : "Show HUD")
                    Button(action: { model.showWorldMap.toggle() }) {
                        Image(systemName: model.showWorldMap ? "map.fill" : "map")
                            .font(.title2.bold())
                            .frame(width: 64, height: 64)
                            .foregroundStyle(.white)
                            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .accessibilityLabel(model.showWorldMap ? "Hide World Map" : "Show World Map")
                }
                .padding()
            }
            #endif
            // Hovered material name pinned to the bottom of the screen
            VStack {
                Spacer()
                if let name = model.hoveredMaterialName {
                    Text(name)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
                        .padding(.bottom, hudBottomReserved + 12)
                }
            }
        }
        .onAppear { model.resetClock() }
        .onChange(of: scenePhase) { _, _ in model.resetClock() }
        .onReceive(timer) { _ in
            if scenePhase == .active {
                model.update(at: ProcessInfo.processInfo.systemUptime)
            }
        }
        .sheet(isPresented: $showingDiagnostics, onDismiss: { model.resetClock() }) {
            DiagnosticsView(model: model, dismiss: { showingDiagnostics = false })
        }
        .sheet(isPresented: $showingHelp, onDismiss: { model.resetClock() }) {
            VStack(alignment: .leading, spacing: 12) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Cave Run").font(.headline)
                        Text("Descend the shaft. Paint materials with drag. Cycle materials with [/].")
                        Text("Lava creates fire. Fire burns pitch and oil. Water quenches fire and creates steam.")
                        Text("macOS: A/D or arrows move, W/up/space jumps, [/] cycles material, R restarts, N new run.")
                        Text("iOS: use the on-screen controls.")
                    }
                }
                Button("Done") { showingHelp = false }
            }
            .padding(24)
            .frame(maxWidth: 480)
        }
        }
    }

    private var hudBottomReserved: Double {
        #if os(iOS)
        96
        #else
        0
        #endif
    }

    #if os(iOS)
    private var cycleMaterialButton: some View {
        Image(systemName: "paintbrush.fill")
            .font(.title2.bold())
            .frame(width: 64, height: 64)
            .foregroundStyle(.white)
            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
            .onTapGesture { model.cycleWandMaterial(1) }
            .accessibilityLabel("Cycle Material")
            .accessibilityAddTraits(.isButton)
    }
    #endif

    #if os(iOS)
    private func controlButton(_ title: String, symbol: String, control: GameplayControl) -> some View {
        Image(systemName: symbol)
            .font(.title2.bold())
            .frame(width: 64, height: 64)
            .foregroundStyle(.white)
            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in model.setTouch(control, pressed: true) }
                .onEnded { _ in model.setTouch(control, pressed: false) })
            .accessibilityLabel(title)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.activateControl(control) }
    }
    #endif

    private func formatPlayTime(_ ticks: UInt64) -> String {
        let seconds = Int(ticks / 60)
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

struct DiagnosticsView: View {
    @ObservedObject var model: GameModel
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Diagnostics").font(.headline)
            Text("Submitted FPS: \(model.framesPerSecond, specifier: "%.1f")")
            Text("Tick: \(model.snapshot.map { String($0.tick) } ?? "unavailable")")
            Text("Chunks rendered: \(model.renderedChunks.map(String.init) ?? "unavailable")")
            Text("Chunks allocated: \(model.snapshot.map { String($0.chunks.count) } ?? "unavailable")")
            if let character = model.character {
                Text("Character: \(character.position.x), \(character.position.y)")
            } else {
                Text("Character: unavailable")
            }
            // Telemetry (last 600 samples)
            let t = model.telemetrySummary
            if t.tickP50 > 0 || t.frameP50 > 0 {
                Divider()
                Text("Telemetry (last 600 samples)").font(.headline)
                Text("Tick:        p50=\(t.tickP50)µs  p95=\(t.tickP95)µs  max=\(t.tickMax)µs")
                Text("Publish:     p50=\(t.publishP50)µs  p95=\(t.publishP95)µs  max=\(t.publishMax)µs")
                Text("Frame:       p50=\(t.frameP50)µs  p95=\(t.frameP95)µs  max=\(t.frameMax)µs")
                Text("Rasterize:   p50=\(t.rasterizeP50)µs")
                Text("LightMap:    p50=\(t.lightMapP50)µs")
                Text("Sim/Wall:    \(t.simWallRatio, specifier: "%.3f")x")
            }
            Button("Done", action: dismiss)
        }
        .font(.system(.body, design: .monospaced))
        .padding(24)
        .frame(minWidth: 320, alignment: .leading)
    }
}