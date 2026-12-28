/// A part of the witch that can come off: a ragdoll of its own, which flies,
/// lands and lies there until she meets it again, or for good once she is dead.
///
/// Cosmetic, like `WitchBody`: it only reads the world. It never throws; where
/// it cannot come off it stays worn, and where it cannot go on it returns.
public struct DetachedPiece: Equatable, Sendable {
    /// Before this many ticks off, meeting the owner does not return the piece.
    static let minimumTicksFree = 30
    /// A piece nobody meets returns after this many ticks off.
    static let maximumTicksFree = 1800

    /// Q8 per tick. Up, and across away from the blast.
    private static let impulseUp: Int32 = 384
    private static let impulseAcross: Int32 = 320

    private let definition: DetachedPieceDefinition
    private var body: RagdollBody

    public private(set) var isFree = false
    /// Steps taken since the piece came off, 0 while worn.
    public private(set) var ticksFree = 0
    /// The owner's when the piece came off.
    public private(set) var facing: RagdollFacing = .right
    /// Raised every time the piece comes off or returns. Only whether two counts
    /// differ means anything.
    public private(set) var discontinuityCount: UInt64 = 0

    /// World positions in Q8, one per joint. Meaningful only while `isFree`.
    public var positions: [FixedPoint] { body.positions }

    /// A worn piece.
    init(_ definition: DetachedPieceDefinition) {
        self.definition = definition
        body = Self.restingBody(definition)
    }

    /// Takes the piece off its owner, whose joints are at `ownerPositions` and
    /// whose character box is at `box`, and blows it up and away from `center`.
    /// Returns false and changes nothing if it is off already, a joint is out of
    /// bounds, or no cell in the middle column of the box is open.
    @discardableResult
    mutating func detach(from ownerPositions: [FixedPoint], facing ownerFacing: RagdollFacing, box: CellPosition,
                         awayFrom center: CellPosition, sample: (CellPosition) -> DetachedPieceCell) -> Bool {
        guard !isFree, areInBounds(ownerPositions),
              let anchor = Self.anchor(in: box, isBlocked: { sample($0) != .open }) else { return false }
        let side = (anchor.x - center.x).signum()
        let direction = side == 0 ? -Int32(ownerFacing.sign) : Int32(side)
        do {
            // One target per joint: the piece inherits no motion from its owner,
            // and driving a body without driven joints clears its last flight.
            var index = 0
            while index < definition.sourceJoints.count {
                try body.drive(joint: index, to: ownerPositions[definition.sourceJoints[index].rawValue])
                index += 1
            }
            body.facing = ownerFacing
            try body.release(from: anchor,
                             impulse: FixedPoint(x: Self.impulseAcross * direction, y: Self.impulseUp),
                             isBlocked: { sample($0) != .open })
        } catch {
            body = Self.restingBody(definition)
            return false
        }
        facing = ownerFacing
        isFree = true
        ticksFree = 0
        discontinuityCount &+= 1
        return true
    }

    /// Steps a free piece by one tick, for an owner whose character box is at
    /// `box`. The piece returns when it met an unavailable cell, touches the box
    /// after `minimumTicksFree`, or has been off for `maximumTicksFree`.
    mutating func advance(box: CellPosition, sample: (CellPosition) -> DetachedPieceCell) {
        guard isFree else { return }
        ticksFree += 1
        guard ticksFree < Self.maximumTicksFree else {
            reattach()
            return
        }
        var metUnavailableCell = false
        body.step(isBlocked: { cell in
            switch sample(cell) {
            case .open: return false
            case .blocked: return true
            case .unavailable:
                metUnavailableCell = true
                return true
            }
        })
        if metUnavailableCell || (ticksFree >= Self.minimumTicksFree && touches(box)) {
            reattach()
        }
    }

    /// Steps a free piece by one tick for an owner who no longer picks it up:
    /// nothing returns it.
    mutating func stepWithoutReturning(isBlocked: (CellPosition) -> Bool) {
        guard isFree else { return }
        ticksFree += 1
        body.step(isBlocked: isBlocked)
    }

    /// Puts the piece back on its owner. A worn piece stays as it is.
    mutating func reattach() {
        guard isFree else { return }
        isFree = false
        ticksFree = 0
        discontinuityCount &+= 1
    }

    /// A free body in the reference pose. The piece shows none of it: worn, it
    /// is drawn from its owner's joints.
    private static func restingBody(_ definition: DetachedPieceDefinition) -> RagdollBody {
        do {
            return try RagdollBody(rig: definition.rig,
                                   pose: definition.sourceJoints.map { WitchRig.referencePose[$0.rawValue] },
                                   facing: .right)
        } catch {
            preconditionFailure("the piece's reference pose is invalid: \(error)")
        }
    }

    private func areInBounds(_ ownerPositions: [FixedPoint]) -> Bool {
        var index = 0
        while index < definition.sourceJoints.count {
            guard RagdollCollision.isInBounds(ownerPositions[definition.sourceJoints[index].rawValue]) else {
                return false
            }
            index += 1
        }
        return true
    }

    /// The highest open cell in the middle column of the character box at `box`.
    static func anchor(in box: CellPosition, isBlocked: (CellPosition) -> Bool) -> CellPosition? {
        let x = box.x + FixtureCharacter.width / 2
        var y = box.y + FixtureCharacter.height - 1
        while y >= box.y {
            if !RagdollCollision.blocked(x: x, y: y, isBlocked: isBlocked) { return CellPosition(x: x, y: y) }
            y -= 1
        }
        return nil
    }

    private func touches(_ box: CellPosition) -> Bool {
        var index = 0
        while index < definition.sourceJoints.count {
            let position = body.positions[index]
            let x = RagdollCollision.cell(position.x) - box.x
            let y = RagdollCollision.cell(position.y) - box.y
            if x >= 0, x < FixtureCharacter.width, y >= 0, y < FixtureCharacter.height { return true }
            index += 1
        }
        return false
    }
}
