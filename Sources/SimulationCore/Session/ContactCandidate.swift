/// A material-contact event offered during the material pass and played after it.
struct ContactCandidate: Equatable {
    let group: ContactGroup
    let material: Material
    let secondaryMaterial: Material?
    let position: CellPosition
    let intensity: UInt8
    /// Chebyshev distance in buckets to the character's bucket; 0 without a character.
    let characterDistance: Int
    /// Picks the kept candidate within its group; never affects the group's rank.
    let key: ContactKey

    init(reaction actor: Material, other: Material, position: CellPosition,
         intensity: UInt8, characterBucket: ContactBucket?, key: ContactKey) {
        let bucket = ContactBucket(containing: position)
        group = .reaction(actor: actor, other: other, bucket: bucket)
        material = actor
        secondaryMaterial = other
        self.position = position
        self.intensity = intensity
        characterDistance = Self.distance(from: bucket, to: characterBucket)
        self.key = key
    }

    /// `faller` landing in a resting `liquid`; plays at the landing cell.
    init(splash faller: Material, liquid: Material, position: CellPosition,
         intensity: UInt8, characterBucket: ContactBucket?, key: ContactKey) {
        let bucket = ContactBucket(containing: position)
        group = .splash(faller: faller, liquid: liquid, bucket: bucket)
        material = faller
        secondaryMaterial = liquid
        self.position = position
        self.intensity = intensity
        characterDistance = Self.distance(from: bucket, to: characterBucket)
        self.key = key
    }

    /// A sustained burning event: `.fire` plays alone, a burning flammable plays
    /// with `.fire` so the host's fire-crackle fallback applies.
    init(burning material: Material, position: CellPosition, characterBucket: ContactBucket?,
         key: ContactKey) {
        let bucket = ContactBucket(containing: position)
        group = .burning(bucket: bucket)
        self.material = material
        secondaryMaterial = material == .fire ? nil : .fire
        self.position = position
        intensity = MaterialContact.sustainedFireIntensity
        characterDistance = Self.distance(from: bucket, to: characterBucket)
        self.key = key
    }

    /// Strict total order over distinct groups; true means `self` is kept and played first.
    /// Reactions precede splashes and splashes precede burning, then nearer to the
    /// character, then bucket y and x, then the material raw values.
    func ranksBefore(_ other: ContactCandidate) -> Bool {
        if group.rank != other.group.rank { return group.rank < other.group.rank }
        if characterDistance != other.characterDistance { return characterDistance < other.characterDistance }
        let bucket = group.bucket
        let otherBucket = other.group.bucket
        if bucket.y != otherBucket.y { return bucket.y < otherBucket.y }
        if bucket.x != otherBucket.x { return bucket.x < otherBucket.x }
        if material != other.material { return material.rawValue < other.material.rawValue }
        return (secondaryMaterial ?? material).rawValue < (other.secondaryMaterial ?? other.material).rawValue
    }

    private static func distance(from bucket: ContactBucket, to characterBucket: ContactBucket?) -> Int {
        guard let characterBucket else { return 0 }
        return max(abs(bucket.x - characterBucket.x), abs(bucket.y - characterBucket.y))
    }
}
