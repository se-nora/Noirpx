import SimulationCore

extension SandboxRunner {
    /// 16 hex digits identifying the run's current state. FNV-1a over
    /// `CaveRun.sessionDigest` (materials, heat, motion, rigid bodies, RNG,
    /// creatures) plus what it leaves out and a video shows or a later tick
    /// reads: the player, the run counters, and the projectiles in flight.
    ///
    /// The committed value for each catalog scenario is its end state; see
    /// `Tests/ScenarioFingerprints`.
    public var fingerprint: String {
        var hash: UInt64 = 0xcbf29ce484222325
        func append(_ word: UInt64) {
            hash = (hash ^ word) &* 0x100000001b3
        }
        func append(signed value: Int) {
            append(UInt64(bitPattern: Int64(value)))
        }
        append(run.sessionDigest)
        append(signed: run.character.position.x)
        append(signed: run.character.position.y)
        append(signed: run.health)
        switch run.outcome {
        case .playing: append(0)
        case .died: append(1)
        }
        append(signed: Int(run.runGold))
        append(signed: Int(run.runKills))
        let projectiles = run.simulation.snapshot.projectiles
        append(UInt64(projectiles.count))
        for projectile in projectiles {
            append(projectile.id)
            append(UInt64(projectile.blueprintId.utf8.count))
            for byte in projectile.blueprintId.utf8 { append(UInt64(byte)) }
            append(projectile.hasImpacted ? 1 : 0)
            append(signed: Int(projectile.position.x))
            append(signed: Int(projectile.position.y))
            append(signed: Int(projectile.velocity.x))
            append(signed: Int(projectile.velocity.y))
            append(UInt64(projectile.age))
        }
        let digits = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - digits.count) + digits
    }

    /// The fingerprint after `scenario` has played its whole time box.
    public static func endStateFingerprint(of scenario: SandboxScenario) throws -> String {
        var runner = try SandboxRunner(scenario: scenario)
        while !runner.isFinished {
            try runner.step()
        }
        return runner.fingerprint
    }
}
