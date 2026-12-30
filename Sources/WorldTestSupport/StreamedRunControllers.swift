import SimulationCore

/// Walks toward the guide corridor's center one row below the character and
/// falls down it, slowing the fall by levitating while the corridor runs away
/// sideways; jumps when a sideways move has been blocked for four ticks.
/// Still standing after twelve blocked ticks means an overhang stops both the
/// step and the jump: it backs off (further each time), then takes a running
/// jump, levitating until it lands. In a sanctuary it never slows its fall: it
/// walks to the exit hole while its feet are in hall rows (through the hall
/// floor) and to the undercroft floor's opening below them.
public struct DescentController {
    let generator: StreamedWorldGenerator
    private var lastX: Int?
    private var lastHorizontal = 0
    private var blockedTicks = 0
    private var phase = Phase.descend
    private var retreats = 0

    /// How far the body center may be from its target before a fall is slowed.
    private static let steeringSlack = 8

    private enum Phase {
        case descend
        case retreat(ticks: Int)
        case leap(left: Bool)
    }

    public init(generator: StreamedWorldGenerator) {
        self.generator = generator
    }

    public mutating func input(for character: FixtureCharacter) -> (horizontal: Int, jump: Bool, heldJump: Bool) {
        let position = character.position
        blockedTicks = lastHorizontal != 0 && position.x == lastX ? blockedTicks + 1 : 0
        let room = sanctuary(at: position)
        let offset = targetX(below: position, in: room) - FixtureCharacter.width / 2 - position.x
        let toward = abs(offset) <= 1 ? 0 : offset.signum()
        lastX = position.x
        lastHorizontal = toward
        switch phase {
        case .descend:
            if character.grounded, toward != 0, blockedTicks >= 12 {
                retreats += 1
                phase = .retreat(ticks: 12 * retreats)
            }
            return (toward, character.grounded && toward != 0 && blockedTicks >= 4,
                    room == nil && !character.grounded && abs(offset) > Self.steeringSlack)
        case .retreat(let ticks):
            blockedTicks = 0
            phase = ticks > 1 ? .retreat(ticks: ticks - 1) : .leap(left: false)
            return (-toward, false, false)
        case .leap(let left):
            blockedTicks = 0
            if left, character.grounded { phase = .descend; return (toward, false, false) }
            phase = .leap(left: left || !character.grounded)
            return (toward, !left, true)
        }
    }

    /// The sanctuary whose rows hold the body's bottom row `position.y`.
    private func sanctuary(at position: CellPosition) -> StreamedSanctuary? {
        generator.sanctuaries.first { ($0.crossingDepth - 30)...($0.crossingDepth + 33) ~= -1 - position.y }
    }

    /// The column the body center steers to from its bottom row `position.y`.
    private func targetX(below position: CellPosition, in room: StreamedSanctuary?) -> Int {
        guard let room else { return generator.corridorCenterX(atY: position.y - 1) }
        return -1 - position.y <= room.crossingDepth + 13 ? room.exitX : room.undercroftExitX
    }
}

/// Walks one way along a band's gallery. Over a cavern that opens the gallery
/// floor it levitates at floor height. After a fall it rests until its
/// levitation is recharged, then climbs back, stepping away from an overhang
/// that stops the climb. On a ledge above the gallery floor whose way on is
/// blocked, it backs off until it drops from the ledge.
public struct GalleryController {
    private enum Phase {
        case walk
        case rest
        case climb(ticks: Int)
        case retreat(ticks: Int)
    }

    let direction: Int
    private let generator: StreamedWorldGenerator
    private let band: Int
    private var phase = Phase.walk
    private var last: CellPosition?
    private var blockedTicks = 0
    private var retreats = 0

    public init(direction: Int, band: Int, generator: StreamedWorldGenerator) {
        self.direction = direction
        self.band = band
        self.generator = generator
    }

    /// The feet row of a body standing on the gallery floor at `x`.
    private func floorRow(atX x: Int) -> Int {
        generator.galleryCenterY(band: band, atX: x) - StreamedWorldGenerator.galleryHalfHeight
    }

    public mutating func input(for character: FixtureCharacter) -> (horizontal: Int, jump: Bool, heldJump: Bool) {
        let position = character.position
        let isStill = position == last
        blockedTicks = position.x == last?.x ? blockedTicks + 1 : 0
        last = position
        let floor = max(floorRow(atX: position.x), floorRow(atX: position.x + 8 * direction))
        switch phase {
        case .walk:
            if character.grounded, position.y > floor + 2, blockedTicks >= 8 {
                return retreat()
            }
            if character.grounded, position.y < floor - 12 || blockedTicks >= 8 {
                phase = .rest
                return (0, false, false)
            }
            return (direction, character.grounded && blockedTicks >= 4, !character.grounded && position.y < floor)
        case .rest:
            guard character.levitationEnergy >= character.effectiveMaxLevitationEnergy else { return (0, false, false) }
            phase = .climb(ticks: 0)
            return (0, true, true)
        case .climb(let ticks):
            if position.y >= floor + 2 {
                phase = .walk
                blockedTicks = 0
                return (direction, false, true)
            }
            if ticks > 4, isStill || character.grounded {
                let input = retreat()
                return (input.horizontal, false, true)
            }
            phase = .climb(ticks: ticks + 1)
            return (direction, false, true)
        case .retreat(let ticks):
            if ticks > 1 {
                phase = .retreat(ticks: ticks - 1)
            } else {
                phase = character.grounded ? .rest : .climb(ticks: 0)
            }
            return (-direction, false, !character.grounded && position.y < floor)
        }
    }

    private mutating func retreat() -> (horizontal: Int, jump: Bool, heldJump: Bool) {
        retreats += 1
        phase = .retreat(ticks: 8 * (1 + retreats % 6))
        return (-direction, false, false)
    }
}
