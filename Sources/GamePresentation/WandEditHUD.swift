#if canImport(SwiftUI)
import SimulationCore
import SwiftUI

/// Sanctuary wand edit overlay: shows wand slots with drag-and-drop rearrangement,
/// spell removal, and commit/discard buttons.
public struct WandEditHUD: View {
    @Binding private var wandEditMode: Bool
    @Binding private var wandEditBuffer: [Spell?]
    private let wand: Wand
    private let onCommit: () -> Void
    private let onDiscard: () -> Void
    private let onMove: (Int, Int) -> Void
    private let onRemove: (Int) -> Void

    @State private var dragSource: Int? = nil
    @State private var dragLocation: CGPoint? = nil
    @State private var slotFrames: [Int: CGRect] = [:]

    public init(
        wandEditMode: Binding<Bool>,
        wandEditBuffer: Binding<[Spell?]>,
        wand: Wand,
        onCommit: @escaping () -> Void,
        onDiscard: @escaping () -> Void,
        onMove: @escaping (Int, Int) -> Void,
        onRemove: @escaping (Int) -> Void
    ) {
        self._wandEditMode = wandEditMode
        self._wandEditBuffer = wandEditBuffer
        self.wand = wand
        self.onCommit = onCommit
        self.onDiscard = onDiscard
        self.onMove = onMove
        self.onRemove = onRemove
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header
            HStack {
                Text("Wand Edit").fontWeight(.bold)
                Spacer()
                Text("CAP:\(wand.capacity) CD:\(wand.castDelayTicks) RC:\(wand.rechargeTimeTicks) MANA:\(wand.manaMax)/\(wand.manaRegenPerTick)/tick SPREAD:\(wand.spreadDegrees)°")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }

            // Slot grid with frame tracking for drag hit-test
            let slotSize: CGFloat = 56
            LazyVGrid(columns: [GridItem(.fixed(slotSize))], spacing: 8) {
                ForEach(0..<wand.capacity, id: \.self) { index in
                    WandEditSlotView(
                        index: index,
                        spell: index < wandEditBuffer.count ? wandEditBuffer[index] : nil,
                        isDragging: dragSource == index,
                        onDragStart: { dragSource = index },
                        onDragEnd: { location in
                            // Find target slot by hit-testing drag end location
                            let target = slotFrames.first(where: { _, frame in
                                frame.contains(location)
                            })?.key
                            if let source = dragSource, let target, source != target {
                                onMove(source, target)
                            }
                            dragSource = nil
                            dragLocation = nil
                        },
                        onDragLocationChange: { dragLocation = $0 },
                        onRemove: { onRemove(index) }
                    )
                    .background(
                        GeometryReader { geo in
                            Color.clear
                                .preference(key: SlotFrameKey.self, value: [index: geo.frame(in: .named("wandEdit"))])
                        }
                    )
                }
            }
            .coordinateSpace(name: "wandEdit")
            .onPreferenceChange(SlotFrameKey.self) { frames in
                slotFrames = frames
            }

            // Commit / Discard buttons
            HStack(spacing: 12) {
                Button("Commit", action: onCommit)
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                Button("Discard", action: onDiscard)
                    .buttonStyle(.bordered)
                    .tint(.red)
                Spacer()
            }
            .padding(.top, 4)

            Text("Drag to rearrange • Tap ✕ to remove")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(.white.opacity(0.3), lineWidth: 1)
        )
    }
}

private struct SlotFrameKey: PreferenceKey {
    static var defaultValue: [Int: CGRect] { [:] }
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

private struct WandEditSlotView: View {
    let index: Int
    let spell: Spell?
    let isDragging: Bool
    let onDragStart: () -> Void
    let onDragEnd: (CGPoint) -> Void
    let onDragLocationChange: (CGPoint) -> Void
    let onRemove: () -> Void

    @State private var hover = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            // Slot background
            RoundedRectangle(cornerRadius: 8)
                .fill(spell != nil ? .black.opacity(0.6) : .gray.opacity(0.2))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(
                            isDragging ? .yellow : (spell != nil ? .white.opacity(0.4) : .white.opacity(0.15)),
                            lineWidth: isDragging ? 3 : 1
                        )
                )
                .frame(width: 56, height: 56)

            // Spell content
            if let spell {
                VStack(spacing: 2) {
                    Circle()
                        .fill(wandEditMaterialColor(spell.blueprint.primaryMaterial))
                        .frame(width: 32, height: 32)
                    Text(spell.blueprint.name)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
            } else {
                Image(systemName: "plus")
                    .font(.title2)
                    .foregroundStyle(.white.opacity(0.3))
            }

            // Remove button (only when slot has spell)
            if spell != nil {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.red)
                        .background(.black.opacity(0.7), in: Circle())
                }
                .offset(x: 4, y: -4)
            }
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    onDragStart()
                    onDragLocationChange(value.location)
                }
                .onEnded { value in
                    onDragEnd(value.location)
                }
        )
    }
}

/// Color used to render a material's swatch throughout the wand edit HUD.
private func wandEditMaterialColor(_ m: SimulationCore.Material) -> Color {
    switch m {
    case .sand: return .yellow
    case .water: return .blue
    case .fire: return .orange
    case .steam: return .white
    case .lava: return .red
    case .acid: return .green
    case .blood: return .pink
    case .gold: return .yellow
    case .magicLiquid: return .purple
    case .slime: return .green
    case .ice: return .cyan
    case .gunpowder: return .gray
    case .oil: return .brown
    case .pitch: return .black
    case .solid: return .gray
    case .empty: return .clear
    case .crystal: return .blue
    case .sanctuaryWall: return .gray
    }
}

#endif