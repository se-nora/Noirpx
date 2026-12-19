import SimulationCore

/// The input of one simulation tick, independent of the device that produced it.
///
/// Held fields describe the state at the tick. One-shot fields describe events
/// since the previous tick and apply once; `clearOneShots()` resets them.
/// `horizontal` counts as held, although an accessibility left/right pulse is
/// meant for one tick only and `clearOneShots()` leaves it in place. Order is
/// kept within each array, not across arrays.
///
/// The initializer clamps `horizontal` and `brushRadius`. Assigning a property
/// and decoding do not, so consumers clamp before use. Decoding takes a missing
/// or `null` key as the `.empty` value and ignores unknown keys, so recordings
/// stay readable across field changes; a wrong type throws.
public struct InputSnapshot: Sendable, Equatable, Codable {
    /// One paint of the single cell `cell`.
    public struct PaintClick: Sendable, Equatable, Codable {
        public let cell: CellPosition
        public let material: Material

        public init(cell: CellPosition, material: Material) {
            self.cell = cell
            self.material = material
        }
    }

    /// One brush stroke from `from` to `to`, both ends included.
    public struct PaintStroke: Sendable, Equatable, Codable {
        public let from: CellPosition
        public let to: CellPosition
        public let radius: UInt8
        public let material: Material

        public init(from: CellPosition, to: CellPosition, radius: UInt8, material: Material) {
            self.from = from
            self.to = to
            self.radius = min(max(radius, 1), InputSnapshot.maxBrushRadius)
            self.material = material
        }
    }

    public static let maxBrushRadius = UInt8(BrushShape.maxRadius)
    public static let empty = InputSnapshot()

    // MARK: Held

    public var horizontal: Int8
    public var heldJump: Bool
    public var paintHeld: Bool
    public var paintCell: CellPosition?
    public var castHeld: Bool
    public var castAim: CellPosition?
    public var brushRadius: UInt8
    public var selectedMaterial: Material
    public var explosionBrushSelected: Bool

    // MARK: One-shot

    public var jump: Bool
    public var paintPressed: Bool
    public var paintPressCell: CellPosition?
    public var castPressed: Bool
    public var paintClicks: [PaintClick]
    public var paintStrokes: [PaintStroke]
    public var fluidActions: [FluidAction]
    public var wandSlotDelta: Int8
    public var craftingActions: [CraftingAction]
    public var runControl: RunControlRequest?

    public init(
        horizontal: Int8 = 0,
        heldJump: Bool = false,
        paintHeld: Bool = false,
        paintCell: CellPosition? = nil,
        castHeld: Bool = false,
        castAim: CellPosition? = nil,
        brushRadius: UInt8 = 1,
        selectedMaterial: Material = .sand,
        explosionBrushSelected: Bool = false,
        jump: Bool = false,
        paintPressed: Bool = false,
        paintPressCell: CellPosition? = nil,
        castPressed: Bool = false,
        paintClicks: [PaintClick] = [],
        paintStrokes: [PaintStroke] = [],
        fluidActions: [FluidAction] = [],
        wandSlotDelta: Int8 = 0,
        craftingActions: [CraftingAction] = [],
        runControl: RunControlRequest? = nil
    ) {
        self.horizontal = min(max(horizontal, -1), 1)
        self.heldJump = heldJump
        self.paintHeld = paintHeld
        self.paintCell = paintCell
        self.castHeld = castHeld
        self.castAim = castAim
        self.brushRadius = min(max(brushRadius, 1), Self.maxBrushRadius)
        self.selectedMaterial = selectedMaterial
        self.explosionBrushSelected = explosionBrushSelected
        self.jump = jump
        self.paintPressed = paintPressed
        self.paintPressCell = paintPressCell
        self.castPressed = castPressed
        self.paintClicks = paintClicks
        self.paintStrokes = paintStrokes
        self.fluidActions = fluidActions
        self.wandSlotDelta = wandSlotDelta
        self.craftingActions = craftingActions
        self.runControl = runControl
    }

    /// Decodes without clamping. A missing or `null` key keeps the value of
    /// `.empty`, and unknown keys are ignored; a wrong type throws.
    public init(from decoder: any Decoder) throws {
        self = InputSnapshot()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try container.decodeIfPresent(Int8.self, forKey: .horizontal) { horizontal = value }
        if let value = try container.decodeIfPresent(Bool.self, forKey: .heldJump) { heldJump = value }
        if let value = try container.decodeIfPresent(Bool.self, forKey: .paintHeld) { paintHeld = value }
        paintCell = try container.decodeIfPresent(CellPosition.self, forKey: .paintCell)
        if let value = try container.decodeIfPresent(Bool.self, forKey: .castHeld) { castHeld = value }
        castAim = try container.decodeIfPresent(CellPosition.self, forKey: .castAim)
        if let value = try container.decodeIfPresent(UInt8.self, forKey: .brushRadius) { brushRadius = value }
        if let value = try container.decodeIfPresent(Material.self, forKey: .selectedMaterial) {
            selectedMaterial = value
        }
        if let value = try container.decodeIfPresent(Bool.self, forKey: .explosionBrushSelected) {
            explosionBrushSelected = value
        }
        if let value = try container.decodeIfPresent(Bool.self, forKey: .jump) { jump = value }
        if let value = try container.decodeIfPresent(Bool.self, forKey: .paintPressed) { paintPressed = value }
        paintPressCell = try container.decodeIfPresent(CellPosition.self, forKey: .paintPressCell)
        if let value = try container.decodeIfPresent(Bool.self, forKey: .castPressed) { castPressed = value }
        if let value = try container.decodeIfPresent([PaintClick].self, forKey: .paintClicks) {
            paintClicks = value
        }
        if let value = try container.decodeIfPresent([PaintStroke].self, forKey: .paintStrokes) {
            paintStrokes = value
        }
        if let value = try container.decodeIfPresent([FluidAction].self, forKey: .fluidActions) {
            fluidActions = value
        }
        if let value = try container.decodeIfPresent(Int8.self, forKey: .wandSlotDelta) { wandSlotDelta = value }
        if let value = try container.decodeIfPresent([CraftingAction].self, forKey: .craftingActions) {
            craftingActions = value
        }
        runControl = try container.decodeIfPresent(RunControlRequest.self, forKey: .runControl)
    }

    /// Resets the one-shot fields and leaves the held fields unchanged.
    public mutating func clearOneShots() {
        jump = false
        paintPressed = false
        paintPressCell = nil
        castPressed = false
        paintClicks = []
        paintStrokes = []
        fluidActions = []
        wandSlotDelta = 0
        craftingActions = []
        runControl = nil
    }
}

extension InputSnapshot {
    /// The movement fields the core's `CaveRun.advance(input:activeChunks:)`
    /// reads. `CharacterInput` clamps `horizontal` to -1...1, so a raw value
    /// assigned after initialization or decoded maps to the same range.
    public var characterInput: CharacterInput {
        CharacterInput(horizontal: Int(horizontal), jump: jump, heldJump: heldJump)
    }
}
