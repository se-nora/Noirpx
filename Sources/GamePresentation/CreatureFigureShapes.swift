import SimulationCore

/// The shapes of every kind, back to front, in the lengths of `CreatureFigure`.
enum CreatureFigureShapes {
    private typealias Draft = CreatureFigureDraft
    private typealias Place = CreatureFigureDraft.Place

    static func plan(for kind: Creature.Kind) -> CreatureFigurePlan {
        var draft = Draft(kind)
        switch kind {
        case .crawler: crawler(&draft)
        case .basher: basher(&draft)
        case .scuttler: scuttler(&draft)
        case .bounder: bounder(&draft)
        case .skitter: skitter(&draft)
        case .emberwing: emberwing(&draft)
        case .slimeskimmer: slimeskimmer(&draft)
        case .crystalstalker: crystalstalker(&draft)
        case .spitling: spitling(&draft)
        case .chargeshade: chargeshade(&draft)
        case .burstback: burstback(&draft)
        case .turretmoth: turretmoth(&draft)
        case .healmender: healmender(&draft)
        case .cowardmite: cowardmite(&draft)
        case .suicidegrub: suicidegrub(&draft)
        case .smallWorm: smallWorm(&draft)
        case .largeWorm: largeWorm(&draft)
        case .broodmaw: broodmaw(&draft)
        case .broodmite: broodmite(&draft)
        case .splitwing: splitwing(&draft)
        case .splitling: splitling(&draft)
        case .hexmage: hexmage(&draft)
        case .summoner: summoner(&draft)
        case .minion: minion(&draft)
        }
        return draft.plan
    }

    // MARK: - Crawlers

    /// A beetle: a domed shell with its split line over a brown head, feelers and
    /// thin legs.
    private static func crawler(_ draft: inout Draft) {
        let skin = draft.ramp(140, 88, 62)
        let farSkin = draft.flat(84, 52, 46)
        let mandible = draft.flat(236, 206, 150)
        let eye = draft.flat(255, 220, 80)
        draft.limbs(.leg, .far, farSkin)
        draft.capsule(Place("head", 2, 4), Place("head", 10, 13), 3, 3, farSkin)
        draft.capsule("trunk", "head", 6, 8, skin)
        draft.capsule(Place("head", 5, -6), Place("jaw", 0, -3), 3, 3, mandible)
        draft.limbs(.leg, .near, skin)
        draft.polygon([Place("trunk", 9, -8), Place("trunk", 11, 1), Place("trunk", 4, 11), Place("spine1", 5, 17),
                       Place("spine1", -7, 14), Place("spine1", -14, 5), Place("spine1", -16, -7)], draft.thin)
        draft.capsule(Place("trunk", 6, 5), Place("spine1", -14, -3), 3, 3, draft.crease)
        draft.mark(Place("head", 3, 0), 1, 2, eye)
    }

    /// A bull: a high hump, a bone horn and an underbite on pillar legs.
    private static func basher(_ draft: inout Draft) {
        let bone = draft.ramp(236, 220, 184)
        let hoof = draft.flat(46, 26, 22)
        let jaw = draft.darkBody(176)
        let eye = draft.flat(255, 214, 48)
        draft.limbs(.leg, .far, draft.shade)
        draft.capsule(Place("footFar1", -2, -2), Place("footFar1", 3, -2), 3, 3, hoof, along: .level)
        draft.capsule(Place("footFar2", -2, -2), Place("footFar2", 3, -2), 3, 3, hoof, along: .level)
        draft.capsule(Place("spine1", -10, 6), Place("spine1", -18, -12), 3, 3, draft.shade)
        draft.capsule("spine1", "trunk", 14, 18, draft.body)
        draft.limbs(.leg, .near, extra: 1, draft.plain)
        draft.capsule(Place("footNear1", -2, -2), Place("footNear1", 3, -2), 3, 3, hoof, along: .level)
        draft.capsule(Place("footNear2", -2, -2), Place("footNear2", 3, -2), 3, 3, hoof, along: .level)
        draft.capsule(Place("head", -2, 0), Place("head", 3, -1), 12, 11, draft.body, isRaised: true)
        draft.capsule(Place("head", 2, -10), "jaw", 7, 6, jaw)
        draft.capsule(Place("head", 5, -7), Place("jaw", 4, 6), 3, 3, draft.crease)
        draft.polygon([Place("jaw", -2, 1), Place("jaw", 5, 1), Place("jaw", 5, 14)], bone)
        draft.polygon([Place("head", -5, 8), Place("head", 9, 5), Place("headHorn1", 6, -7), Place("headHorn1", 3, 7),
                       Place("headHorn1", -5, -6)], bone, along: .joint("headHorn1"))
        draft.mark(Place("head", 3, 0), 2, 2, eye)
    }

    /// A flat plate between high thin knees, every leg with a pale tip.
    private static func scuttler(_ draft: inout Draft) {
        let tip = draft.flat(255, 240, 200)
        let leg = draft.flat(116, 68, 28)
        let white = draft.flat(255, 255, 255)
        let pupil = draft.flat(20, 14, 20)
        draft.limbs(.leg, .far, draft.crease)
        draft.limbs(.leg, .near, leg)
        for leg in [1, 2, 3, 4] {
            draft.mark(Place("footNear\(leg)", 0, -1), 1, 1, tip, along: .level)
        }
        draft.capsule("head", "jaw", 4, 3, leg)
        draft.polygon([Place("spine1", -13, -2), Place("spine1", -7, 7), Place("trunk", 3, 9), Place("head", 5, 6),
                       Place("head", 9, 0), Place("head", 5, -5), Place("spine1", -6, -6)], draft.thin)
        draft.mark(Place("head", 0, 0), 2, 2, white, along: .level)
        draft.mark(Place("head", 4, 0), 1, 1, pupil, along: .level)
    }

    /// A tick: a round body with pale dots on its back and a small head.
    private static func broodmite(_ draft: inout Draft) {
        let head = draft.flat(74, 58, 36)
        let dot = draft.flat(244, 250, 190)
        let eye = draft.flat(255, 80, 48)
        draft.limbs(.leg, .far, draft.crease)
        draft.capsule("trunk", Place("head", 1, 0), 6, 7, head)
        draft.capsule("head", "jaw", 4, 3, head)
        draft.limbs(.leg, .near, head)
        draft.spot(Place("trunk", 0, 2), 16, draft.thin)
        for (forward, up) in [(-11, 1), (-2, 8), (4, -3)] {
            draft.mark(Place("trunk", forward, up), 2, 2, dot)
        }
        draft.mark(Place("head", 2, 1), 2, 1, eye)
    }

    /// All ears: two wide leaves over a small face with white eyes.
    private static func cowardmite(_ draft: inout Draft) {
        let inner = draft.flat(206, 76, 84)
        let white = draft.flat(255, 255, 255)
        let pupil = draft.flat(24, 16, 32)
        draft.limbs(.leg, .far, draft.shade)
        for (horn, forward) in [("headHorn2", -1), ("headHorn1", 1)] {
            draft.polygon([Place("head", 2 * forward - 2, 2), Place(horn, -7 + 3 * forward, -6),
                           Place(horn, -5 + 5 * forward, 1), Place(horn, 6 * forward, 6),
                           Place(horn, 5 + 5 * forward, 1), Place(horn, 7 + 3 * forward, -6),
                           Place("head", 2 * forward + 3, 2)], draft.plain, along: .joint(horn))
            draft.capsule(Place(horn, 2 * forward, -8), Place(horn, 4 * forward, 0), 3, 3, inner)
        }
        draft.capsule("trunk", "head", 5, 6, draft.thin)
        draft.capsule("head", "jaw", 4, 3, draft.plain)
        draft.limbs(.leg, .near, draft.plain)
        draft.mark(Place("head", -1, 0), 2, 2, white, along: .level)
        draft.mark(Place("head", 3, 0), 1, 1, pupil, along: .level)
    }

    /// The front half of something: teeth ahead, a raw cut behind, a raised tail.
    private static func splitling(_ draft: inout Draft) {
        let cut = draft.flat(226, 30, 40)
        let bone = draft.flat(255, 226, 206)
        let mouth = draft.flat(36, 10, 34)
        let tooth = draft.flat(255, 255, 240)
        draft.limbs(.leg, .far, draft.shade)
        draft.capsule("trunk", "tailSegment1", 3, 3, draft.thin, along: .level)
        draft.capsule("tailSegment1", "tailSegment2", 3, 3, draft.thin)
        draft.capsule(Place("trunk", -9, 7), Place("trunk", -9, -5), 4, 4, cut, along: .level)
        draft.mark(Place("trunk", -13, 0), 1, 1, bone, along: .level)
        draft.spot(Place("trunk", 3, 2), 10, draft.thin, along: .level)
        draft.limbs(.leg, .near, draft.plain)
        draft.mark(Place("trunk", 1, -7), 4, 3, mouth, along: .level)
        for forward in [1, 9] { draft.mark(Place("trunk", forward, 1), 1, 1, tooth, along: .level) }
        for forward in [5, 13] { draft.mark(Place("trunk", forward, -7), 1, 1, tooth, along: .level) }
        draft.mark(Place("trunk", 5, 6), 1, 1, tooth, along: .level)
    }

    /// An imp: a big head with two red horns on a small body.
    private static func minion(_ draft: inout Draft) {
        let horn = draft.flat(204, 44, 52)
        let mouth = draft.flat(70, 26, 34)
        draft.limbs(.leg, .far, draft.shade)
        draft.capsule("trunk", "tailSegment1", 3, 3, draft.shade)
        draft.capsule("tailSegment1", "tailSegment2", 3, 3, draft.shade)
        draft.spot("tailSegment2", 4, draft.seam)
        draft.capsule("trunk", Place("trunk", 3, 1), 6, 6, draft.shade)
        draft.limbs(.leg, .near, draft.plain)
        draft.capsule(Place("head", -5, 6), Place("headHorn1", -5, 5), 4, 3, horn)
        draft.capsule(Place("head", 7, 6), Place("headHorn1", 16, 3), 4, 3, horn)
        draft.capsule("head", Place("head", 2, 0), 10, 10, draft.thin)
        draft.capsule("head", "jaw", 6, 4, draft.plain)
        draft.mark(Place("head", 3, 0), 1, 2, mouth, along: .level)
        draft.mark(Place("head", 3, -8), 3, 1, mouth, along: .level)
    }

    /// Long folded legs under a crown of pale facetted shards.
    private static func crystalstalker(_ draft: inout Draft) {
        let shard = draft.flat(222, 250, 255)
        let facet = draft.flat(96, 146, 214)
        let eye = draft.flat(255, 90, 120)
        draft.limbs(.leg, .far, draft.crease)
        for (horn, lean, base) in [("backHorn2", -10, -8), ("backHorn1", 6, 8), ("backHorn1", -3, 0)] {
            draft.polygon([Place("spine1", base - 7, -2), Place(horn, lean - 7, -2), Place(horn, lean, 15),
                           Place(horn, lean + 1, -3), Place("spine1", base + 1, -2)], shard, along: .joint(horn))
            draft.polygon([Place(horn, lean, 15), Place(horn, lean + 7, -3), Place("spine1", base + 7, -2),
                           Place("spine1", base + 1, -2), Place(horn, lean + 1, -3)], facet, along: .joint(horn))
        }
        draft.capsule("spine1", "trunk", 8, 8, draft.body)
        draft.capsule("trunk", "head", 7, 7, draft.body)
        draft.capsule("head", "jaw", 4, 3, draft.plain)
        draft.limbs(.leg, .near, draft.plain)
        draft.mark(Place("head", 1, 0), 2, 2, eye)
    }

    /// A small front that drags a swollen abdomen with light bands and egg spots.
    private static func broodmaw(_ draft: inout Draft) {
        let band = draft.flat(166, 226, 170)
        let egg = draft.flat(255, 240, 190)
        let fang = draft.flat(240, 226, 190)
        let eye = draft.flat(255, 70, 60)
        draft.limbs(.leg, .far, draft.crease)
        draft.capsule("trunk", "head", 9, 8, draft.shade)
        draft.capsule("spine1", Place("spine1", -2, -2), 22, 21, draft.body, isRaised: true)
        for (forward, high) in [(-13, 11), (0, 17), (13, 11)] {
            draft.capsule(Place("spine1", forward, high), Place("spine1", forward, 1), 3, 3, band)
        }
        for (forward, up) in [(-16, -11), (-4, -15), (8, -11)] {
            draft.mark(Place("spine1", forward, up), 2, 2, egg, along: .level)
        }
        draft.capsule("head", "jaw", 5, 3, draft.shade)
        draft.capsule("jaw", Place("jaw", 2, -4), 3, 3, fang)
        draft.limbs(.leg, .near, draft.plain)
        draft.mark(Place("head", 1, 1), 2, 2, eye)
    }

    // MARK: - Hoppers

    /// A frog: a pale belly, a wide mouth and an eye on top of its head.
    private static func bounder(_ draft: inout Draft) {
        let belly = draft.flat(236, 214, 244)
        let iris = draft.flat(255, 236, 96)
        let pupil = draft.flat(24, 10, 34)
        draft.limbs(.leg, .far, extra: 1, draft.shade)
        draft.capsule("trunk", "head", 10, 9, draft.thin)
        draft.capsule("head", "jaw", 7, 4, draft.thin)
        draft.capsule(Place("trunk", 14, -6), Place("jaw", -5, -7), 6, 4, belly)
        draft.capsule(Place("head", 3, -5), Place("jaw", 3, -1), 3, 3, draft.crease)
        draft.capsule("kneeNear2", "footNear2", 3, 3, draft.plain)
        draft.capsule("kneeNear1", "footNear1", 4, 4, draft.plain)
        draft.capsule(Place("trunk", -3, -4), "kneeNear1", 7, 5, draft.thin, isRaised: true)
        draft.capsule("footNear1", Place("footNear1", 9, -1), 3, 3, draft.plain, along: .level)
        draft.spot(Place("head", 0, 6), 8, draft.thin)
        draft.mark(Place("head", -1, 5), 2, 2, iris, along: .level)
        draft.mark(Place("head", 3, 5), 1, 2, pupil, along: .level)
    }

    /// A cricket: thick thighs folded above its back, and long feelers.
    private static func skitter(_ draft: inout Draft) {
        let feeler = draft.flat(255, 190, 130)
        let white = draft.flat(255, 255, 255)
        let pupil = draft.flat(40, 8, 12)
        draft.capsule("trunk", "kneeFar1", 4, 3, draft.seam)
        draft.capsule("kneeFar1", "footFar1", 3, 3, draft.crease)
        draft.capsule("trunk", "footFar2", 3, 3, draft.crease)
        draft.capsule(Place("head", 0, 4), Place("head", 5, 21), 3, 3, feeler)
        draft.capsule(Place("head", 4, 3), Place("head", 23, 9), 3, 3, feeler)
        draft.capsule(Place("trunk", -13, -1), "trunk", 4, 5, draft.seam, along: .level)
        draft.capsule("trunk", Place("head", 1, 0), 5, 7, draft.plain)
        draft.capsule("head", "jaw", 4, 3, draft.plain)
        draft.capsule("trunk", "footNear2", 3, 3, draft.plain)
        draft.capsule("kneeNear1", "footNear1", 3, 3, draft.plain)
        draft.capsule(Place("trunk", 1, 0), "kneeNear1", 6, 5, draft.thin)
        draft.mark(Place("head", -1, -1), 2, 2, white, along: .level)
        draft.mark(Place("head", 3, -1), 1, 1, pupil, along: .level)
    }

    // MARK: - Winged

    /// A small bird of prey whose wings and long tail end in flames.
    private static func emberwing(_ draft: inout Draft) {
        let flame = draft.glow(255, 226, 92)
        let ember = draft.flat(196, 40, 16)
        let beak = draft.flat(255, 238, 206)
        let white = draft.flat(255, 255, 255)
        let pupil = draft.flat(40, 12, 12)
        draft.polygon([Place("trunk", -3, 3), Place("wingFarSegment1", -5, 0), Place("wingFarSegment2", -2, 4),
                       Place("wingFarSegment2", 4, -5), Place("trunk", 5, 2)], ember, along: .joint("wingFarSegment1"))
        draft.spot("wingFarSegment2", 4, flame)
        draft.capsule("trunk", "tailSegment1", 4, 4, ember)
        draft.capsule("tailSegment1", "tailSegment2", 4, 3, ember)
        draft.capsule("tailSegment2", Place("tailSegment2", 2, 1), 3, 3, flame)
        draft.capsule(Place("trunk", -3, -1), "trunk", 6, 7, draft.thin)
        draft.capsule("trunk", Place("head", 2, 0), 6, 7, draft.thin)
        draft.capsule(Place("head", 9, -1), Place("head", 14, -4), 3, 3, beak)
        draft.polygon([Place("trunk", 3, 3), Place("wingNearSegment1", 6, 2), Place("wingNearSegment2", 3, 6),
                       Place("wingNearSegment2", -4, -9), Place("wingNearSegment1", -9, -9), Place("trunk", -9, -2)],
                      draft.body, along: .joint("wingNearSegment1"))
        draft.polygon([Place("wingNearSegment2", 5, 5), Place("wingNearSegment2", -7, 9),
                       Place("wingNearSegment2", -4, 0), Place("wingNearSegment2", -10, -7),
                       Place("wingNearSegment2", -1, -7)], flame)
        draft.mark(Place("head", 0, -2), 2, 2, white, along: .level)
        draft.mark(Place("head", 4, -2), 1, 1, pupil, along: .level)
    }

    /// A floating bulb whose snout ends in a pale ring round a dark hole.
    private static func spitling(_ draft: inout Draft) {
        let ring = draft.ramp(255, 214, 170)
        let hole = draft.flat(58, 10, 26)
        let wing = draft.ramp(255, 150, 150)
        let white = draft.flat(255, 250, 220)
        draft.polygon([Place("trunk", 2, 8), Place("wingFarSegment1", -4, 2), Place("wingFarSegment2", 0, 3),
                       Place("wingFarSegment2", 6, -4), Place("wingFarSegment1", 5, -6), Place("trunk", 9, 6)],
                      draft.shade, along: .joint("wingFarSegment1"))
        draft.capsule("trunk", "tailSegment1", 8, 5, draft.body)
        draft.capsule("tailSegment1", "tailSegment2", 5, 3, draft.body)
        draft.capsule("trunk", "head", 16, 11, draft.body)
        draft.capsule("head", "spitter", 8, 5, draft.body)
        draft.capsule(Place("spitter", 0, 6), Place("spitter", 0, -6), 4, 4, ring)
        draft.capsule(Place("spitter", 2, 2), Place("spitter", 2, -2), 3, 3, hole)
        draft.polygon([Place("trunk", -2, 10), Place("wingNearSegment1", 5, 2), Place("wingNearSegment2", 2, 4),
                       Place("wingNearSegment2", -5, 0), Place("wingNearSegment1", -8, -8), Place("trunk", -13, 5)],
                      wing, along: .joint("wingNearSegment1"))
        draft.mark(Place("head", 0, 3), 2, 3, white)
        draft.mark(Place("head", 4, 3), 1, 2, hole)
    }

    /// A flying mine: three tall spikes on a broad back.
    private static func burstback(_ draft: inout Draft) {
        let bone = draft.ramp(248, 226, 178)
        let wing = draft.darkBody(150)
        let mouth = draft.flat(60, 20, 16)
        let eye = draft.flat(255, 246, 120)
        draft.polygon([Place("trunk", -8, 6), Place("wingFarSegment1", 0, 5), Place("wingFarSegment2", -3, 4),
                       Place("wingFarSegment2", 1, -7), Place("trunk", -10, 0)], draft.shade,
                      along: .joint("wingFarSegment1"))
        for (horn, base) in [("backHorn1", -10), ("backHorn2", 3), ("backHorn3", 15)] {
            draft.polygon([Place("trunk", base - 7, 9), Place(horn, -1, 4), Place(horn, 1, 4),
                           Place("trunk", base + 6, 7)], bone, along: .joint(horn))
        }
        draft.capsule(Place("trunk", -8, 0), Place("trunk", 6, 0), 14, 16, draft.body)
        draft.capsule("trunk", "head", 13, 10, draft.body)
        draft.capsule(Place("head", 4, -7), "jaw", 5, 4, wing)
        draft.capsule(Place("head", 6, -4), Place("jaw", 2, 4), 3, 3, mouth)
        draft.polygon([Place("trunk", 2, 5), Place("wingNearSegment1", 2, 6), Place("wingNearSegment2", -3, 5),
                       Place("wingNearSegment2", 0, -8), Place("wingNearSegment1", 3, -11), Place("trunk", 0, -8)],
                      wing, along: .joint("wingNearSegment1"))
        draft.mark(Place("head", 2, 1), 2, 2, eye)
    }

    /// A moth pinned upright: four wings with an eye spot on each side.
    private static func turretmoth(_ draft: inout Draft) {
        let fur = draft.ramp(240, 220, 176)
        let lower = draft.darkBody(184)
        let spot = draft.flat(250, 204, 82)
        let pupil = draft.flat(38, 20, 38)
        let eye = draft.flat(220, 40, 60)
        for (side, out) in [("wingFar", 1), ("wingNear", -1)] {
            let (first, second) = ("\(side)Segment1", "\(side)Segment2")
            draft.polygon([Place("trunk", 2 * out, -2), Place(second, 2 * out, 4), Place(second, 6 * out, -6),
                           Place(second, 0, -14), Place(second, -9 * out, -16), Place("trunk", 3 * out, -14)],
                          lower, along: .joint(second))
            draft.polygon([Place("trunk", 2 * out, 8), Place(first, 2 * out, 10), Place(first, 14 * out, 8),
                           Place(first, 14 * out, -7), Place(first, 5 * out, -17), Place("trunk", 2 * out, -6)],
                          draft.thin, along: .joint(first))
            draft.spot(Place(first, 4 * out, -3), 6, spot)
            draft.mark(Place(first, 4 * out - 3, -5), 2, 2, pupil)
        }
        draft.capsule("trunk", "spine1", 6, 5, fur)
        for horn in ["headHorn2", "headHorn1"] {
            draft.capsule("head", Place(horn, 0, 0), 3, 3, fur)
        }
        draft.capsule("trunk", "head", 6, 7, fur)
        draft.capsule("head", "spitter", 4, 3, pupil)
        draft.mark(Place("head", 1, 1), 2, 2, eye)
    }

    /// A round hovering healer with a pale cross; its feelers end in shining dots.
    private static func healmender(_ draft: inout Draft) {
        let dot = draft.glow(255, 246, 150)
        let wing = draft.ramp(196, 240, 232)
        let white = draft.flat(255, 255, 255)
        let pupil = draft.flat(16, 34, 52)
        draft.polygon([Place("trunk", 0, 5), Place("wingFarSegment1", -4, 2), Place("wingFarSegment2", -2, 5),
                       Place("wingFarSegment2", 6, -2), Place("wingFarSegment1", 8, -6), Place("trunk", 7, 4)], wing,
                      along: .joint("wingFarSegment1"))
        for feeler in ["feeler1", "feeler2"] {
            draft.capsule("head", Place("\(feeler)Segment1", 0, 0), 3, 3, draft.shade)
            draft.capsule(Place("\(feeler)Segment1", 0, 0), Place("\(feeler)Segment2", 0, 0), 3, 3, draft.shade)
        }
        draft.capsule("trunk", "tailSegment1", 6, 3, draft.shade)
        draft.capsule("tailSegment1", "tailSegment2", 3, 3, draft.shade)
        draft.capsule("trunk", "head", 13, 10, draft.thin)
        draft.capsule("head", "jaw", 5, 3, draft.plain)
        draft.polygon([Place("trunk", 3, 9), Place("wingNearSegment1", 5, 3), Place("wingNearSegment2", 0, 6),
                       Place("wingNearSegment2", -5, -5), Place("wingNearSegment1", -8, -9), Place("trunk", -7, 7)],
                      wing, along: .joint("wingNearSegment1"))
        for tip in ["feeler1Segment2", "feeler2Segment2", "tailSegment2"] { draft.spot(Place(tip, 0, 0), 4, dot) }
        draft.mark(Place("trunk", 0, -9), 1, 3, white, along: .level)
        draft.mark(Place("trunk", -4, -5), 3, 1, white, along: .level)
        draft.mark(Place("head", -1, -1), 2, 2, white, along: .level)
        draft.mark(Place("head", 3, -1), 1, 1, pupil, along: .level)
    }

    /// Two bodies in a row, each in its own colour, under wide bat wings.
    private static func splitwing(_ draft: inout Draft) {
        let rear = draft.ramp(84, 92, 214)
        let bone = draft.flat(255, 176, 220)
        let eye = draft.flat(255, 240, 90)
        draft.polygon([Place("trunk", -2, 4), Place("wingFarSegment1", -3, 4), Place("wingFarSegment2", 3, 3),
                       Place("wingFarSegment2", 2, -13), Place("wingFarSegment1", 6, -9),
                       Place("wingFarSegment1", 3, -16), Place("trunk", 6, 3)],
                      draft.crease, along: .joint("wingFarSegment1"))
        draft.capsule(Place("spine1", -7, -1), Place("spine1", -1, -1), 8, 9, rear)
        draft.polygon([Place("trunk", 2, 5), Place("wingNearSegment1", 4, 3), Place("wingNearSegment2", -4, 3),
                       Place("wingNearSegment2", -4, -14), Place("wingNearSegment1", -12, -9),
                       Place("wingNearSegment1", -5, -16), Place("trunk", -8, 4)],
                      draft.shade, along: .joint("wingNearSegment1"))
        draft.capsule("trunk", "wingNearSegment1", 3, 3, bone)
        draft.capsule("wingNearSegment1", "wingNearSegment2", 3, 3, bone)
        draft.capsule("trunk", "head", 9, 9, draft.thin)
        draft.capsule("head", "jaw", 5, 3, draft.plain)
        draft.mark(Place("head", 1, 0), 2, 2, eye)
        draft.mark(Place("spine1", -7, -4), 2, 1, eye)
    }

    // MARK: - Uprights

    /// A hunched brute: a mane over its hump, pale horns, a red eye.
    private static func chargeshade(_ draft: inout Draft) {
        let mane = draft.ramp(48, 26, 78)
        let horn = draft.flat(244, 234, 214)
        let eye = draft.glow(255, 48, 40)
        draft.limbs(.arm, .far, draft.seam)
        draft.limbs(.leg, .far, draft.seam)
        draft.capsule("trunk", "spine1", 9, 13, draft.thin)
        draft.limbs(.leg, .near, extra: 1, draft.plain)
        draft.polygon([Place("spine1", 13, 9), Place("spine1", 8, 21), Place("spine1", -2, 14),
                       Place("spine1", -10, 21), Place("spine1", -12, 7), Place("spine1", -23, 6),
                       Place("spine1", -13, -8), Place("spine1", 0, 4)], mane)
        draft.polygon([Place("headHorn2", 0, 6), Place("headHorn2", 6, -3), Place("head", 5, 5), Place("head", -5, 6),
                       Place("headHorn2", -5, -6)], horn, along: .joint("headHorn2"))
        draft.capsule("head", Place("head", 5, -3), 10, 8, draft.thin)
        draft.polygon([Place("headHorn1", 3, 6), Place("headHorn1", 5, -5), Place("head", 9, 3), Place("head", -1, 7),
                       Place("headHorn1", -4, -4)], horn, along: .joint("headHorn1"))
        draft.capsule(Place("spine1", 3, -5), "elbowNear", 6, 5, draft.thin, isRaised: true)
        draft.capsule("elbowNear", "handNear", 5, 6, draft.thin)
        draft.capsule(Place("handNear", 0, -4), Place("handNear", 5, -4), 3, 3, horn, along: .level)
        draft.mark(Place("head", 3, 0), 2, 2, eye)
    }

    /// Tall and thin: a pointed hat, a face in its shadow, a robe, and a staff with
    /// a shining tip.
    private static func hexmage(_ draft: inout Draft) {
        let hat = draft.ramp(92, 34, 138)
        let face = draft.flat(34, 16, 48)
        let wood = draft.flat(150, 96, 60)
        let spark = draft.glow(150, 255, 240)
        let hand = draft.flat(240, 206, 178)
        let trim = draft.flat(255, 216, 96)
        draft.limbs(.arm, .far, extra: 1, draft.shade)
        robe(&draft, chest: 8, waist: 8, hem: 8, trim: trim)
        // The sleeve lies behind the head, or a raised arm would hide the face.
        draft.capsule("spine1", "elbowNear", 5, 5, draft.thin, isRaised: true)
        draft.capsule("elbowNear", "handNear", 5, 6, draft.thin)
        draft.capsule("head", Place("head", 1, 0), 7, 7, face)
        draft.polygon([Place("headHorn1Segment1", -8, -5), Place("headHorn1Segment1", -5, 3),
                       Place("headHorn1Segment2", -5, 2), Place("headHorn1Segment2", 1, 4),
                       Place("headHorn1Segment1", 5, 2), Place("headHorn1Segment1", 9, -5)], hat,
                      along: .joint("headHorn1Segment1"))
        draft.capsule(Place("head", -11, 3), Place("head", 13, 3), 3, 3, hat)
        draft.capsule(Place("staff", -11, -52), "staff", 3, 3, wood, along: .joint("staff"))
        draft.spot("handNear", 3, hand)
        draft.spot("staff", 6, spark)
        draft.mark(Place("head", 0, -4), 1, 2, spark, along: .level)
        draft.mark(Place("head", 8, -4), 1, 2, spark, along: .level)
    }

    /// Squat and hooded: gold horns, a pale mask, and bright palms raised to call.
    private static func summoner(_ draft: inout Draft) {
        let mask = draft.flat(250, 242, 220)
        let hole = draft.flat(20, 24, 48)
        let hood = draft.darkBody(110)
        let palm = draft.glow(255, 236, 130)
        let gold = draft.flat(255, 196, 70)
        draft.limbs(.arm, .far, extra: 2, draft.shade)
        robe(&draft, chest: 10, waist: 12, hem: 10, trim: gold)
        for (horn, forward) in [("headHorn1", -5), ("headHorn2", 5)] {
            draft.capsule(Place("head", forward, 5), Place(horn, 0, 0), 3, 3, gold)
        }
        draft.capsule("head", Place("head", 0, -6), 10, 10, hood)
        draft.capsule(Place("head", 4, 1), Place("head", 4, -7), 7, 6, mask, along: .level)
        draft.mark(Place("head", -1, -3), 1, 2, hole, along: .level)
        draft.mark(Place("head", 7, -3), 1, 2, hole, along: .level)
        draft.limbs(.arm, .near, extra: 2, draft.plain)
        for hand in ["handNear", "handFar"] { draft.spot(Place(hand, 0, 3), 5, palm, along: .level) }
    }

    /// A robe from the shoulders to the feet: a panel over each leg, so that it
    /// swings with the walk, and cloth between them.
    private static func robe(_ draft: inout Draft, chest: Int, waist: Int, hem: Int, trim: Draft.Tones) {
        // The cloth between the legs. In a crouch the thighs lie level and the
        // panels below thin out, so it has to follow the far knee.
        draft.polygon([Place("trunk", -waist, 0), Place("trunk", waist, 0), Place("footNear1", 0, -2),
                       Place("footFar1", 0, -2), Place("kneeFar1", 0, 0)], draft.shade, along: .level)
        for (side, tones) in [("Far", draft.shade), ("Near", draft.thin)] {
            draft.polygon([Place("trunk", -waist, 0), Place("trunk", waist, 0), Place("knee\(side)1", hem, 0),
                           Place("foot\(side)1", hem, -3), Place("foot\(side)1", -hem, -3),
                           Place("knee\(side)1", -hem, 0)], tones, along: .level)
        }
        draft.capsule("trunk", "spine1", waist, chest, draft.thin)
        draft.capsule(Place("footNear1", -hem + 3, -1), Place("footNear1", hem - 3, -1), 3, 3, trim, along: .level)
    }

    // MARK: - Others

    /// A fish with a tall sail and a forked tail.
    private static func slimeskimmer(_ draft: inout Draft) {
        let sail = draft.ramp(24, 112, 176)
        let belly = draft.flat(206, 255, 214)
        let white = draft.flat(255, 255, 255)
        let pupil = draft.flat(16, 32, 40)
        draft.polygon([Place("tailSegment1", 2, 3), Place("tailSegment2", -3, 7), Place("tailSegment2", 0, -3),
                       Place("tailSegment2", -2, -10), Place("tailSegment1", 2, -3)], sail,
                      along: .joint("tailSegment2"))
        draft.polygon([Place("trunk", 8, 4), Place("fin1", 3, 4), Place("fin1", -8, 14), Place("fin1", -6, 0),
                       Place("trunk", -9, 3)], sail, along: .joint("fin1"))
        draft.capsule("trunk", "tailSegment1", 8, 4, draft.plain)
        draft.capsule("trunk", "head", 11, 8, draft.thin)
        draft.capsule("head", "jaw", 5, 3, draft.plain)
        draft.capsule(Place("trunk", 2, -7), Place("head", 4, -6), 3, 3, belly)
        draft.polygon([Place("trunk", 2, -4), Place("fin2", 1, -3), Place("fin2", -8, -2), Place("trunk", -4, -4)],
                      sail, along: .joint("fin2"))
        draft.mark(Place("head", -1, 0), 2, 2, white, along: .level)
        draft.mark(Place("head", 3, 0), 1, 1, pupil, along: .level)
    }

    /// A fat grub in rolls with a burning fuse on its back.
    private static func suicidegrub(_ draft: inout Draft) {
        let fuse = draft.flat(70, 52, 50)
        let spark = draft.glow(255, 216, 48)
        let core = draft.glow(255, 255, 240)
        let white = draft.flat(255, 255, 255)
        let pupil = draft.flat(40, 8, 30)
        draft.limbs(.leg, .far, draft.seam)
        draft.capsule("trunk", "backHorn1Segment1", 3, 3, fuse)
        draft.capsule("backHorn1Segment1", "backHorn1Segment2", 3, 3, fuse)
        draft.limbs(.leg, .near, draft.plain)
        draft.spot("spine2", 7, draft.thin)
        draft.spot("spine1", 11, draft.thin)
        draft.capsule(Place("trunk", -6, 8), Place("trunk", -10, -10), 3, 3, draft.seam)
        draft.spot(Place("trunk", 2, 0), 13, draft.thin)
        draft.spot(Place("head", 1, 0), 9, draft.thin, isRaised: true)
        draft.polygon([Place("backHorn1Segment2", -12, 0), Place("backHorn1Segment2", -3, 3),
                       Place("backHorn1Segment2", 0, 13), Place("backHorn1Segment2", 3, 3),
                       Place("backHorn1Segment2", 12, 0), Place("backHorn1Segment2", 3, -3),
                       Place("backHorn1Segment2", 0, -10), Place("backHorn1Segment2", -3, -3)], spark, along: .level)
        draft.mark(Place("backHorn1Segment2", -2, -2), 1, 1, core)
        draft.mark(Place("head", 1, 0), 2, 2, white, along: .level)
        draft.mark(Place("head", 5, 0), 1, 1, pupil, along: .level)
    }

    // MARK: - Worms

    /// Rings in two colours; the head is a round mouth full of teeth.
    private static func smallWorm(_ draft: inout Draft) {
        let ring = draft.flat(222, 204, 132)
        let mouth = draft.flat(72, 12, 26)
        let tooth = draft.flat(255, 250, 226)
        worm(&draft, extra: 1, draft.plain)
        for index in draft.jointNames.indices.dropFirst(2).reversed() {
            let half = 5 - index / 3
            draft.capsule(Place("segment\(index + 1)", 0, half), Place("segment\(index + 1)", 0, -half), 3, 3, ring)
        }
        draft.spot(Place("segment1", 4, 0), 9, draft.plain)
        draft.spot(Place("segment1", 5, 0), 8, mouth)
        for (forward, up) in [(-1, 4), (9, 4), (-1, -6), (9, -6)] {
            draft.mark(Place("segment1", forward, up), 1, 1, tooth, along: .level)
        }
    }

    /// A great worm: pale rings, a row of dorsal plates, and mandibles.
    private static func largeWorm(_ draft: inout Draft) {
        let ring = draft.flat(226, 124, 100)
        let plate = draft.ramp(226, 204, 164)
        let mouth = draft.flat(48, 10, 20)
        let eye = draft.glow(255, 210, 60)
        for index in draft.jointNames.indices.dropFirst().reversed() where !index.isMultiple(of: 2) {
            let height = 21 - index / 3
            draft.polygon([Place("segment\(index + 1)", 12, 4), Place("segment\(index + 1)", -10, height),
                           Place("segment\(index + 1)", -10, 4)], plate)
        }
        worm(&draft, extra: 2, draft.plain)
        for index in draft.jointNames.indices.dropFirst().reversed() {
            let half = 7 - index / 4
            draft.capsule(Place("segment\(index + 1)", 8, half), Place("segment\(index + 1)", 8, -half), 3, 3, ring)
        }
        draft.spot("segment1", 12, draft.body)
        draft.spot(Place("segment1", 7, 0), 6, mouth)
        for up in [1, -1] {
            draft.capsule(Place("segment1", 4, 11 * up), Place("segment1", 17, 10 * up), 4, 3, plate)
            draft.capsule(Place("segment1", 17, 10 * up), Place("segment1", 21, 3 * up), 3, 3, plate)
        }
        draft.mark(Place("segment1", -5, 5), 2, 2, eye, along: .level)
    }

    /// The segments from the tail to the head, each reaching to the next.
    private static func worm(_ draft: inout Draft, extra: Int, _ tones: Draft.Tones) {
        for index in draft.jointNames.indices.dropFirst().reversed() {
            let radius = draft.radius(of: "segment\(index + 1)") + extra
            draft.capsule(Place("segment\(index + 1)", 0, 0), Place("segment\(index)", 0, 0), radius, radius, tones)
        }
    }
}
