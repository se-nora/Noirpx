import XCTest
@testable import SimulationCore

/// Every creature kind has a sound skeleton: one tree, one valid rig, cuts that
/// take off what hangs from them, and a figure of its own inside its box.
final class CreatureAnatomyTests: XCTestCase {
    private func forEachKind(_ body: (Creature.Kind, CreatureAnatomy) throws -> Void) rethrows {
        for kind in Creature.Kind.allCases { try body(kind, CreatureAnatomy.anatomy(for: kind)) }
    }

    // MARK: - Tree and rig

    func testJointsFormOneTreeWithParentsFirst() {
        forEachKind { kind, anatomy in
            XCTAssertNil(anatomy.joints[0].parent, "\(kind)")
            for (index, joint) in anatomy.joints.enumerated().dropFirst() {
                guard let parent = joint.parent else {
                    XCTFail("\(kind): \(joint.name) is a second root")
                    continue
                }
                XCTAssertTrue((0..<index).contains(parent), "\(kind): \(joint.name)")
            }
            XCTAssertEqual(anatomy.jointsBeyondCut(at: 0), Array(anatomy.joints.indices), "\(kind)")
            XCTAssertEqual(Set(anatomy.joints.map(\.name)).count, anatomy.joints.count, "\(kind): names repeat")
        }
    }

    func testRigHasTheJointsAndOneRigidRodPerSegment() {
        forEachKind { kind, anatomy in
            XCTAssertEqual(anatomy.rig.jointNames, anatomy.joints.map(\.name), "\(kind)")
            XCTAssertEqual(anatomy.referencePose, anatomy.joints.map(\.referencePosition), "\(kind)")
            let rods = anatomy.rig.rods.map { [$0.from, $0.to] }
            let segments = anatomy.joints.enumerated().compactMap { index, joint in joint.parent.map { [$0, index] } }
            XCTAssertEqual(rods, segments, "\(kind)")
            XCTAssertTrue(anatomy.rig.rods.allSatisfy { $0.stiffness == 256 }, "\(kind)")
            XCTAssertTrue(anatomy.rig.joints.allSatisfy { $0.groundRadius < 256 }, "\(kind)")
        }
    }

    func testOnlyKneesAndElbowsHaveBendLimits() {
        forEachKind { kind, anatomy in
            let middles = Set(anatomy.rig.bendLimits.map { anatomy.joints[$0.middle].name })
            let expected = Set(anatomy.joints.map(\.name).filter { $0.hasPrefix("knee") || $0.hasPrefix("elbow") })
            XCTAssertEqual(middles, expected, "\(kind)")
        }
    }

    // MARK: - Cuts

    func testRootNeckAndSpineOnlyPartOnDeath() {
        forEachKind { kind, anatomy in
            let alive = anatomy.joints.indices.filter { anatomy.canBeCutAlive($0) }
            XCTAssertFalse(alive.isEmpty, "\(kind) can lose nothing")
            for (index, joint) in anatomy.joints.enumerated() {
                let isVital = index == 0 || [.trunk, .neck, .spine].contains(joint.role)
                XCTAssertEqual(alive.contains(index), !isVital, "\(kind): \(joint.name)")
            }
        }
    }

    func testCutTakesExactlyTheDescendants() {
        forEachKind { kind, anatomy in
            for cut in anatomy.joints.indices {
                let expected = anatomy.joints.indices.filter { index in
                    var ancestor: Int? = index
                    while let current = ancestor, current != cut { ancestor = anatomy.joints[current].parent }
                    return ancestor == cut
                }
                XCTAssertEqual(anatomy.jointsBeyondCut(at: cut), expected, "\(kind): \(anatomy.joints[cut].name)")
            }
        }
    }

    func testLegsAndArmsHaveTwoSegmentsOrMore() {
        forEachKind { kind, anatomy in
            for role in [CreaturePartRole.leg, .arm] {
                for (index, joint) in anatomy.joints.enumerated() where joint.role == role {
                    guard let parent = joint.parent, anatomy.joints[parent].role != role else { continue }
                    let chain = anatomy.jointsBeyondCut(at: index).filter { anatomy.joints[$0].role == role }
                    XCTAssertGreaterThanOrEqual(chain.count, 2, "\(kind): \(joint.name)")
                }
            }
        }
    }

    // MARK: - Plans

    func testPlansAndStrengthsAreAsDesigned() {
        let expected: [Creature.Kind: (CreatureBodyPlan, CreatureStrength)] = [
            .crawler: (.crawler, .ordinary), .basher: (.crawler, .sturdy), .scuttler: (.crawler, .frail),
            .crystalstalker: (.crawler, .sturdy), .broodmaw: (.crawler, .sturdy), .broodmite: (.crawler, .ordinary),
            .cowardmite: (.crawler, .frail), .splitling: (.crawler, .frail), .minion: (.crawler, .frail),
            .bounder: (.hopper, .ordinary), .skitter: (.hopper, .frail),
            .emberwing: (.winged, .ordinary), .spitling: (.winged, .ordinary), .burstback: (.winged, .sturdy),
            .turretmoth: (.winged, .sturdy), .healmender: (.winged, .ordinary), .splitwing: (.winged, .ordinary),
            .chargeshade: (.upright, .ordinary), .hexmage: (.upright, .ordinary), .summoner: (.upright, .sturdy),
            .slimeskimmer: (.finned, .frail), .suicidegrub: (.grub, .ordinary),
            .smallWorm: (.worm, .ordinary), .largeWorm: (.worm, .massive),
        ]
        XCTAssertEqual(expected.count, Creature.Kind.allCases.count)
        forEachKind { kind, anatomy in
            XCTAssertEqual(anatomy.plan, expected[kind]?.0, "\(kind)")
            XCTAssertEqual(anatomy.strength, expected[kind]?.1, "\(kind)")
        }
    }

    func testEveryPlanHasItsParts() {
        forEachKind { kind, anatomy in
            let roles = Set(anatomy.joints.map(\.role))
            let required: Set<CreaturePartRole>
            switch anatomy.plan {
            case .crawler, .hopper: required = [.leg, .jaw]
            case .winged: required = [.wing]
            case .upright: required = [.arm, .leg]
            case .finned: required = [.fin, .tail, .jaw]
            case .grub: required = [.leg]
            case .worm: required = [.wormSegment]
            }
            XCTAssertTrue(roles.isSuperset(of: required), "\(kind): \(roles)")
            if anatomy.plan == .winged {
                XCTAssertFalse(roles.isDisjoint(with: [.jaw, .spitter]), "\(kind) has nothing to attack with")
            }
            // A grub blows up instead of biting, a worm bites with its head.
            let attacksWithAPart = anatomy.plan != .grub && anatomy.plan != .worm
            XCTAssertEqual(anatomy.joints.contains(where: \.isWorkingEnd), attacksWithAPart, "\(kind)")
        }
        XCTAssertTrue(CreatureAnatomy.anatomy(for: .healmender).joints.contains { $0.role == .feeler })
        for kind in [Creature.Kind.smallWorm, .largeWorm] {
            XCTAssertEqual(CreatureAnatomy.anatomy(for: kind).joints.count, species(for: kind).segmentCount, "\(kind)")
        }
    }

    func testBasicShotsFollowStrengthAndThickness() throws {
        let expected: [CreatureStrength: (thin: Int, thick: Int)] = [
            .frail: (1, 1), .ordinary: (1, 2), .sturdy: (2, 3), .massive: (6, 10)]
        try forEachKind { kind, anatomy in
            let shots = try XCTUnwrap(expected[anatomy.strength], "\(kind)")
            for index in anatomy.joints.indices.dropFirst() {
                XCTAssertEqual(anatomy.basicShotsToPart(index), anatomy.joints[index].isThick ? shots.thick : shots.thin,
                               "\(kind): \(anatomy.joints[index].name)")
            }
        }
    }

    // MARK: - Shape

    func testCellsAddUpToTheSpeciesTotal() {
        forEachKind { kind, anatomy in
            let entry = species(for: kind)
            XCTAssertEqual(anatomy.joints.map(\.bodyCells).reduce(0, +), entry.corpseCellCount + entry.boneGibCount,
                           "\(kind)")
            XCTAssertTrue(anatomy.joints.allSatisfy { $0.bodyCells >= 0 }, "\(kind)")
        }
    }

    func testReferencePoseStandsInsideTheBox() {
        forEachKind { kind, anatomy in
            let entry = species(for: kind)
            guard anatomy.plan != .worm else {
                // One joint in the cell of each segment, the head's first.
                XCTAssertEqual(anatomy.referencePose,
                               anatomy.joints.indices.map { FixedPoint(x: Int32(-256 * $0), y: 128) }, "\(kind)")
                return
            }
            for joint in anatomy.joints {
                XCTAssertLessThanOrEqual(abs(joint.referencePosition.x), Int32(128 * entry.width), "\(kind): \(joint.name)")
                XCTAssertTrue((0...Int32(256 * entry.height)).contains(joint.referencePosition.y), "\(kind): \(joint.name)")
                if joint.name.hasPrefix("foot") {
                    XCTAssertLessThanOrEqual(joint.referencePosition.y, joint.radius, "\(kind): \(joint.name) is in the air")
                }
            }
        }
    }

    func testRegionsLieInsideTheBoxAroundTheirSegment() {
        forEachKind { kind, anatomy in
            let entry = species(for: kind)
            for joint in anatomy.joints {
                let region = joint.region
                XCTAssertLessThan(region.minX, region.maxX, "\(kind): \(joint.name)")
                XCTAssertLessThan(region.minY, region.maxY, "\(kind): \(joint.name)")
                XCTAssertTrue((region.minX...region.maxX).contains(joint.referencePosition.x), "\(kind): \(joint.name)")
                XCTAssertTrue((region.minY...region.maxY).contains(joint.referencePosition.y), "\(kind): \(joint.name)")
                XCTAssertGreaterThanOrEqual(region.minY, 0, "\(kind): \(joint.name)")
                XCTAssertLessThanOrEqual(region.maxY, Int32(256 * entry.height), "\(kind): \(joint.name)")
                // A worm's segments are hit in their own cells, outside the head's.
                guard anatomy.plan != .worm else { continue }
                XCTAssertGreaterThanOrEqual(region.minX, Int32(-128 * entry.width), "\(kind): \(joint.name)")
                XCTAssertLessThanOrEqual(region.maxX, Int32(128 * entry.width), "\(kind): \(joint.name)")
            }
        }
    }

    func testBoxOriginIsTheBottomCentre() {
        let position = CellPosition(x: -3, y: 7)
        for kind in Creature.Kind.allCases {
            XCTAssertEqual(CreatureAnatomy.boxOrigin(of: kind, at: position),
                           FixedPoint(x: Int32(-3 * 256 + 128 * species(for: kind).width), y: 7 * 256), "\(kind)")
        }
    }

    // MARK: - Figures

    func testNoTwoKindsHaveTheSameFigure() {
        let kinds = Creature.Kind.allCases
        let poses = kinds.map { CreaturePoseSupport.localPose(CreaturePoseSupport.creature($0)) }
        let silhouettes = zip(kinds, poses).map { CreatureSilhouette($1, CreatureAnatomy.anatomy(for: $0)) }
        for first in kinds.indices {
            for second in kinds.indices where second > first {
                let pair = "\(kinds[first]) and \(kinds[second])"
                XCTAssertNotEqual(poses[first], poses[second], pair)
                let (one, other) = (species(for: kinds[first]), species(for: kinds[second]))
                guard one.width == other.width, one.height == other.height else { continue }
                XCTAssertLessThan(silhouettes[first].overlap(with: silhouettes[second]), 0.85, pair)
            }
        }
    }
}
