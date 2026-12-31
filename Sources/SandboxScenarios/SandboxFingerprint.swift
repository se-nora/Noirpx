import SimulationCore

/// FNV-1a over 64-bit words, printed as 16 hex digits.
struct FingerprintHash {
    private var value: UInt64 = 0xcbf29ce484222325

    mutating func append(_ word: UInt64) {
        value = (value ^ word) &* 0x100000001b3
    }

    mutating func append(signed word: Int) {
        append(UInt64(bitPattern: Int64(word)))
    }

    var hex: String {
        let digits = String(value, radix: 16)
        return String(repeating: "0", count: 16 - digits.count) + digits
    }
}

extension SandboxRunner {
    /// 16 hex digits identifying the run's current state. FNV-1a over
    /// `CaveRun.sessionDigest` (materials, thermal state, motion, rigid bodies, RNG,
    /// creatures) plus what it leaves out and a video shows or a later tick
    /// reads: the player, the run counters, and the projectiles in flight.
    ///
    /// The committed value for each catalog scenario is its end state; see
    /// `Tests/ScenarioFingerprints`.
    public var fingerprint: String {
        var hash = FingerprintHash()
        hash.append(run.sessionDigest)
        hash.append(signed: run.character.position.x)
        hash.append(signed: run.character.position.y)
        hash.append(signed: run.health)
        switch run.outcome {
        case .playing: hash.append(0)
        case .died: hash.append(1)
        }
        hash.append(signed: Int(run.runGold))
        hash.append(signed: Int(run.runKills))
        let projectiles = run.simulation.snapshot.projectiles
        hash.append(UInt64(projectiles.count))
        for projectile in projectiles {
            hash.append(projectile.id)
            hash.append(UInt64(projectile.blueprintId.utf8.count))
            for byte in projectile.blueprintId.utf8 { hash.append(UInt64(byte)) }
            hash.append(projectile.hasImpacted ? 1 : 0)
            hash.append(signed: Int(projectile.position.x))
            hash.append(signed: Int(projectile.position.y))
            hash.append(signed: Int(projectile.velocity.x))
            hash.append(signed: Int(projectile.velocity.y))
            hash.append(UInt64(projectile.age))
        }
        return hash.hex
    }
}

extension StreamedSandboxRunner {
    /// 16 hex digits identifying the run's current state: FNV-1a over the
    /// last step's `SimulationSnapshot.digest`, the character position, the
    /// world tick, the health in thousandths, the outcome, and the creature
    /// population's digest (`StreamedCreatures.appendCreatureDigest` from 0).
    public var fingerprint: String {
        var hash = FingerprintHash()
        hash.append(run.snapshot.digest)
        hash.append(signed: run.character.position.x)
        hash.append(signed: run.character.position.y)
        hash.append(signed: Int(run.currentTick))
        hash.append(signed: run.vitals.healthThousandths)
        switch run.vitals.outcome {
        case .playing: hash.append(0)
        case .died: hash.append(1)
        }
        hash.append(run.creaturePopulation.appendCreatureDigest(0))
        return hash.hex
    }
}

extension SandboxScenario {
    /// The fingerprint after the scenario has played its whole time box on
    /// the runner of its run kind; a streamed run streams by
    /// `streamedResidency` (pass a fresh `StreamedRunCamera`), which a Cave
    /// Run scenario ignores.
    public func endStateFingerprint(streamedResidency: some StreamedRunResidencySource) throws -> String {
        switch world {
        case .cave:
            var runner = try SandboxRunner(scenario: self)
            while !runner.isFinished {
                try runner.step()
            }
            return runner.fingerprint
        case .streamed:
            var runner = try StreamedSandboxRunner(scenario: self, residency: streamedResidency)
            while !runner.isFinished {
                try runner.step()
            }
            return runner.fingerprint
        }
    }
}
