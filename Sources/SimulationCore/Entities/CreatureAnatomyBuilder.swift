/// How a kind moves, measured once from its species and its figure.
struct CreatureManner: Equatable, Sendable {
    let boxWidth: Int32
    let boxHeight: Int32
    let moveInterval: Int
    let windUpTicks: Int
    let attackCooldown: Int
    let isClimber: Bool
    let isCaster: Bool
    /// Q8 distance of one gait cycle.
    var stride: Int
    let beatRate: Int
    let beatReach: Int
    /// Whether the hands are above the shoulders at rest, so that they strike
    /// downwards instead of upwards.
    let holdsArmsUp: Bool
}

/// Turns a `CreatureFigure` into a `CreatureAnatomy`.
enum CreatureAnatomyBuilder {
    private static let trunkInverseMass = 1
    private static let limbInverseMass = 2
    private static let limbEndInverseMass = 4
    private static let rigidStiffness: Int32 = 256
    /// Half a cell across.
    private static let thickSegmentRadius: Int32 = 64
    /// Below one cell: a joint this far above the ground stays out of the cells below.
    private static let largestGroundRadius: Int32 = 240

    /// A joint before regions and cells are shared out.
    private struct Draft {
        let name: String
        let parent: Int?
        let role: CreaturePartRole
        let position: FixedPoint
        let radius: Int32
        let segmentRadius: Int32
        let isWorkingEnd: Bool
        let rule: CreaturePoseRule
    }

    /// The tree while it grows.
    private struct Sketch {
        var drafts: [Draft] = []
        /// Middle joints of legs and arms, with their neighbours.
        var bends: [(upper: Int, middle: Int, lower: Int)] = []

        mutating func add(_ name: String, _ role: CreaturePartRole, at point: CreatureFigure.Point,
                          parent: Int?, isWorkingEnd: Bool = false, rule: CreaturePoseRule) -> Int {
            drafts.append(Draft(name: name, parent: parent, role: role,
                                position: CreatureAnatomyBuilder.position(point),
                                radius: 16 * point.radius, segmentRadius: 16 * point.link,
                                isWorkingEnd: isWorkingEnd, rule: rule))
            return drafts.count - 1
        }

        /// A chain of joints from `parent` outwards. `rule` gets the order in the chain.
        mutating func addChain(_ name: String, _ role: CreaturePartRole, _ points: [CreatureFigure.Point],
                               parent: Int, rule: (Int) -> CreaturePoseRule) {
            var last = parent
            for order in points.indices {
                last = add(points.count == 1 ? name : "\(name)Segment\(order + 1)", role, at: points[order],
                           parent: last, isWorkingEnd: role.hasWorkingEnd && order == points.count - 1,
                           rule: rule(order))
            }
        }
    }

    static func anatomy(figure: CreatureFigure, species: CreatureSpecies) -> CreatureAnatomy {
        let sketch = figure.plan == .worm ? wormSketch(figure, species) : bodySketch(figure)
        let drafts = sketch.drafts
        let boxWidth = Int32(256 * species.width)
        let boxHeight = Int32(256 * species.height)
        let cells = sharedCells(species.corpseCellCount + species.boneGibCount, over: drafts)
        let joints = drafts.indices.map { index in
            let draft = drafts[index]
            return CreatureAnatomy.Joint(
                name: draft.name, parent: draft.parent, role: draft.role, referencePosition: draft.position,
                radius: draft.radius, segmentRadius: draft.segmentRadius,
                isThick: draft.segmentRadius >= thickSegmentRadius, isWorkingEnd: draft.isWorkingEnd,
                region: figure.plan == .worm
                    ? wormRegion(draft)
                    : region(of: draft, parent: draft.parent.map { drafts[$0] },
                             boxWidth: boxWidth, boxHeight: boxHeight),
                bodyCells: cells[index])
        }
        let holdsArmsUp = sketch.bends.contains {
            drafts[$0.middle].role == .arm && drafts[$0.lower].position.y > drafts[$0.upper].position.y
        }
        let unfitted = CreatureManner(
            boxWidth: boxWidth, boxHeight: boxHeight, moveInterval: species.moveInterval,
            windUpTicks: species.windUpTicks, attackCooldown: species.attackCooldown,
            isClimber: species.movementMode == .climber, isCaster: species.attackMode == .caster,
            stride: Int(16 * figure.stride), beatRate: figure.beatRate, beatReach: figure.beatReach,
            holdsArmsUp: holdsArmsUp)
        let (manner, poseRules) = withFittedGait(unfitted, plan: figure.plan, drafts: drafts)
        return CreatureAnatomy(
            plan: figure.plan, strength: figure.strength, joints: joints,
            rig: rig(sketch), referencePose: drafts.map(\.position), poseRules: poseRules, manner: manner)
    }

    /// Shortens the stride to what the legs can take without a foot slipping.
    /// Hoppers do not walk.
    private static func withFittedGait(_ manner: CreatureManner, plan: CreatureBodyPlan,
                                       drafts: [Draft]) -> (CreatureManner, [CreaturePoseRule]) {
        var rules = drafts.map(\.rule)
        let knees = plan == .hopper ? [] : rules.indices.filter {
            if case .knee = rules[$0] { true } else { false }
        }
        guard !knees.isEmpty else { return (manner, rules) }
        let legs = knees.map { index -> CreatureGait.HungLeg in
            guard case .knee(let leg) = rules[index] else { preconditionFailure("a knee has a leg") }
            var trunk: [FixedPoint] = []
            var joint = drafts[index].parent
            while let current = joint {
                trunk.insert(drafts[current].position, at: 0)
                joint = drafts[current].parent
            }
            return CreatureGait.HungLeg(leg: leg, trunk: trunk)
        }
        let unit = Int(manner.boxHeight) / 16
        let gait = CreatureGait.fitted(
            legs, plan: plan, wanted: manner.stride,
            postures: [CreaturePosture(), .chasing(plan, manner, unit: unit), .fleeing(plan, manner, unit: unit)],
            unit: unit)
        for (index, leg) in zip(knees, gait.legs) { rules[index] = .knee(leg) }
        var manner = manner
        manner.stride = gait.stride
        return (manner, rules)
    }

    private static func position(_ point: CreatureFigure.Point) -> FixedPoint {
        FixedPoint(x: 16 * point.x, y: 16 * point.y)
    }

    // MARK: - Joints

    private static func bodySketch(_ figure: CreatureFigure) -> Sketch {
        var sketch = Sketch()
        let root = sketch.add("trunk", .trunk, at: figure.trunk, parent: nil, rule: .root)
        // Joints that limbs and spikes can hang from, by their order in the spine.
        var body = [root]
        for order in figure.spine.indices {
            body.append(sketch.add("spine\(order + 1)", .spine, at: figure.spine[order], parent: body[order],
                                   rule: .spine(order: order + 1)))
        }
        /// The trunk part closest to `point`, the first of equals.
        func nearest(to point: CreatureFigure.Point) -> Int {
            func distance(_ order: Int) -> Int64 {
                let line = RagdollVector(from: sketch.drafts[body[order]].position, to: position(point))
                return line.x * line.x + line.y * line.y
            }
            return body.indices.dropFirst().reduce(0) { distance($1) < distance($0) ? $1 : $0 }
        }

        // An upright's spine rises to its chest; any other's leads to the rear.
        let front = figure.plan == .upright ? body.count - 1 : 0
        var head = root
        if let point = figure.head {
            head = sketch.add("head", .neck, at: point, parent: body[front], rule: .head)
        }
        switch figure.mouth {
        case .jaw(let point):
            _ = sketch.add("jaw", .jaw, at: point, parent: head, isWorkingEnd: true, rule: .jaw)
        case .spitter(let point):
            _ = sketch.add("spitter", .spitter, at: point, parent: head, isWorkingEnd: true, rule: .spitter)
        case .none:
            break
        }
        for (index, points) in figure.headHorns.enumerated() {
            sketch.addChain("headHorn\(index + 1)", .horn, points, parent: head) { _ in .onHead }
        }
        for (index, points) in figure.backHorns.enumerated() {
            let order = nearest(to: points[0])
            sketch.addChain("backHorn\(index + 1)", .horn, points, parent: body[order]) { _ in .onBody(order: order) }
        }
        for (index, points) in figure.feelers.enumerated() {
            sketch.addChain("feeler\(index + 1)", .feeler, points, parent: head) { .feeler(order: $0) }
        }
        addArm("Near", figure.armNear, staff: figure.staff, isFar: false, chest: body[front], to: &sketch)
        addArm("Far", figure.armFar, staff: [], isFar: true, chest: body[front], to: &sketch)
        for (name, points) in [("wingNear", figure.wingNear), ("wingFar", figure.wingFar)] where !points.isEmpty {
            let outward = points[0].x < figure.trunk.x ? -1 : 1
            sketch.addChain(name, .wing, points, parent: root) { .wing(outward: outward, order: $0) }
        }
        for (index, point) in figure.fins.enumerated() {
            sketch.addChain("fin\(index + 1)", .fin, [point], parent: root) { _ in .fin(index: index) }
        }
        let rear = figure.plan == .upright ? root : body[body.count - 1]
        sketch.addChain("tail", .tail, figure.tail, parent: rear) { .tail(order: $0) }

        for (index, leg) in figure.legs.enumerated() {
            let hip = body[nearest(to: leg.foot)]
            for isFar in [false, true] {
                addLeg(leg, index: index, isFar: isFar, hip: hip, figure: figure, to: &sketch)
            }
        }
        return sketch
    }

    private static func addArm(_ side: String, _ points: [CreatureFigure.Point], staff: [CreatureFigure.Point],
                               isFar: Bool, chest: Int, to sketch: inout Sketch) {
        guard !points.isEmpty else { return }
        precondition(points.count == 2, "an arm has an elbow and a hand")
        let outward = position(points[0]).x < sketch.drafts[chest].position.x ? -1 : 1
        let elbow = sketch.add("elbow\(side)", .arm, at: points[0], parent: chest,
                               rule: .arm(outward: outward, isFar: isFar, order: 0))
        let hand = sketch.add("hand\(side)", .arm, at: points[1], parent: elbow, isWorkingEnd: true,
                              rule: .arm(outward: outward, isFar: isFar, order: 1))
        sketch.bends.append((chest, elbow, hand))
        sketch.addChain("staff", .staff, staff, parent: hand) { _ in .staff(outward: outward) }
    }

    private static func addLeg(_ leg: CreatureFigure.Leg, index: Int, isFar: Bool, hip: Int,
                               figure: CreatureFigure, to sketch: inout Sketch) {
        func shifted(_ point: CreatureFigure.Point) -> CreatureFigure.Point {
            CreatureFigure.Point(point.x + (isFar ? figure.farShift : 0), point.y, point.radius, link: point.link)
        }
        let (knee, foot) = (shifted(leg.knee), shifted(leg.foot))
        let pose = CreatureLeg(
            limb: CreatureLimb(upper: sketch.drafts[hip].position, middle: position(knee), lower: position(foot)),
            foot: position(foot),
            // Neighbouring legs, and the two of a pair, take turns.
            isHalfCycleAhead: (index % 2 == 1) != isFar,
            isFront: figure.plan != .upright && position(foot).x > sketch.drafts[0].position.x)
        let side = isFar ? "Far" : "Near"
        let kneeIndex = sketch.add("knee\(side)\(index + 1)", .leg, at: knee, parent: hip, rule: .knee(pose))
        let footIndex = sketch.add("foot\(side)\(index + 1)", .leg, at: foot, parent: kneeIndex, rule: .foot)
        sketch.bends.append((hip, kneeIndex, footIndex))
    }

    /// One joint per segment, each one cell behind the last, thinner to the tail.
    private static func wormSketch(_ figure: CreatureFigure, _ species: CreatureSpecies) -> Sketch {
        precondition(species.segmentCount >= 2, "a worm has a head and at least one segment behind it")
        var sketch = Sketch()
        let last = Int32(species.segmentCount - 1)
        for index in 0..<species.segmentCount {
            let order = Int32(index)
            let radius = figure.trunk.radius - (figure.trunk.radius - figure.tailRadius) * order / last
            _ = sketch.add("segment\(index + 1)", .wormSegment,
                           at: CreatureFigure.Point(-16 * order, figure.trunk.y, radius),
                           parent: index == 0 ? nil : index - 1, rule: .segment)
        }
        return sketch
    }

    // MARK: - Rig

    private static func rig(_ sketch: Sketch) -> RagdollRig {
        let drafts = sketch.drafts
        func inverseMass(_ index: Int) -> Int {
            let draft = drafts[index]
            if draft.role.isVital || draft.role == .wormSegment { return trunkInverseMass }
            return drafts.contains { $0.parent == index } ? limbInverseMass : limbEndInverseMass
        }
        do {
            return try RagdollRig(
                joints: drafts.indices.map {
                    .init(name: drafts[$0].name, referencePosition: drafts[$0].position,
                          inverseMass: inverseMass($0), groundRadius: min(drafts[$0].radius, largestGroundRadius))
                },
                rods: drafts.compactMap { draft in
                    draft.parent.map {
                        .init(from: drafts[$0].name, to: draft.name, stiffness: rigidStiffness)
                    }
                },
                bendLimits: sketch.bends.map { bend in
                    let limb = CreatureLimb(upper: drafts[bend.upper].position,
                                            middle: drafts[bend.middle].position,
                                            lower: drafts[bend.lower].position)
                    let span = RagdollVector(from: drafts[bend.upper].position, to: drafts[bend.lower].position)
                    return .init(upper: drafts[bend.upper].name, middle: drafts[bend.middle].name,
                                 lower: drafts[bend.lower].name, direction: limb.bend,
                                 minimumSpan: Int32(span.length / 2))
                },
                tuning: RagdollTuning(
                    gravity: 64, substeps: 4, iterations: 8, damping: 4, friction: 32, speedCap: 4096))
        } catch {
            preconditionFailure("the figure makes no valid rig: \(error)")
        }
    }

    // MARK: - Regions and cells

    private static func region(of draft: Draft, parent: Draft?, boxWidth: Int32,
                               boxHeight: Int32) -> CreatureAnatomy.Region {
        let near = parent?.position ?? draft.position
        let far = draft.position
        return CreatureAnatomy.Region(
            minX: max(min(near.x, far.x) - draft.radius, -boxWidth / 2),
            minY: max(min(near.y, far.y) - draft.radius, 0),
            maxX: min(max(near.x, far.x) + draft.radius, boxWidth / 2),
            maxY: min(max(near.y, far.y) + draft.radius, boxHeight))
    }

    /// Every segment of a worm is hit in its own cell.
    private static func wormRegion(_ draft: Draft) -> CreatureAnatomy.Region {
        CreatureAnatomy.Region(minX: draft.position.x - 128, minY: 0, maxX: draft.position.x + 128, maxY: 256)
    }

    /// `total` cells shared out by the drawn area of each segment, the leftover
    /// ones to the largest remainders and, between equals, to the earlier joint.
    private static func sharedCells(_ total: Int, over drafts: [Draft]) -> [Int] {
        let areas = drafts.map { draft -> Int in
            let length = draft.parent.map {
                Int(RagdollVector(from: drafts[$0].position, to: draft.position).length)
            } ?? 0
            return 2 * Int(draft.segmentRadius) * length + 3 * Int(draft.radius) * Int(draft.radius)
        }
        let whole = areas.reduce(0, +)
        var shares = areas.map { total * $0 / whole }
        let order = areas.indices.sorted {
            let (first, second) = (total * areas[$0] % whole, total * areas[$1] % whole)
            return first == second ? $0 < $1 : first > second
        }
        for index in order.prefix(total - shares.reduce(0, +)) { shares[index] += 1 }
        return shares
    }
}
