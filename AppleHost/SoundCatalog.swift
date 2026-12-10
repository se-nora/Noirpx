import AVFoundation
import Foundation
import SimulationCore

/// The sound effects of `AudioManifest.json` version 3: each logical key's
/// takes, gain and retrigger window, and one looped bed per biome.
struct SoundCatalog: Sendable, Equatable {
    struct Take: Sendable, Equatable {
        /// Path below the bundle's resource directory, with extension.
        let resource: String
        /// Decoded region of an `.m4a` take; nil for a `.caf`, which is
        /// decoded whole.
        let startFrame: Int64?
        let frames: UInt32?
    }

    struct Sound: Sendable, Equatable {
        let takes: [Take]
        /// Applied to the samples once, at decode.
        let gain: Float
        /// Ticks within which the same key does not play again in one bucket.
        let retriggerTicks: UInt64
    }

    struct Bed: Sendable, Equatable {
        let resource: String
        let region: MusicLoopRegion
        let gain: Float
    }

    enum ParseError: Error, Equatable {
        case missingManifest
        case unsupportedVersion(Int)
        case invalidSound(String)
        case invalidBed(String)
    }

    static let defaultRetriggerTicks: UInt64 = 4
    static let empty = SoundCatalog(sounds: [:], beds: [:])

    let sounds: [String: Sound]
    let beds: [String: Bed]
}

extension SoundCatalog {
    private struct Header: Decodable {
        let version: Int
    }

    private struct Document: Decodable {
        struct Take: Decodable {
            let resource: String
            let startFrame: Int64?
            let frames: UInt32?
        }
        struct Sound: Decodable {
            let takes: [Take]
            let gain: Float
            let retriggerTicks: UInt64?
        }
        struct Bed: Decodable {
            let resource: String
            let loopStartFrame: Int64
            let loopFrames: UInt32
            let gain: Float
        }
        let sounds: [String: Sound]
        let beds: [String: Bed]
    }

    /// Fails closed: another version, or any entry that cannot play, rejects the
    /// whole document.
    init(json: Data) throws {
        let decoder = JSONDecoder()
        let version = try decoder.decode(Header.self, from: json).version
        guard version == 3 else { throw ParseError.unsupportedVersion(version) }
        let document = try decoder.decode(Document.self, from: json)

        sounds = try Dictionary(uniqueKeysWithValues: document.sounds.map { key, sound in
            let takes = sound.takes.map {
                Take(resource: $0.resource, startFrame: $0.startFrame, frames: $0.frames)
            }
            guard !takes.isEmpty, takes.allSatisfy(Self.isPlayable), sound.gain > 0 else {
                throw ParseError.invalidSound(key)
            }
            return (key, Sound(takes: takes, gain: sound.gain,
                               retriggerTicks: sound.retriggerTicks ?? Self.defaultRetriggerTicks))
        })
        beds = try Dictionary(uniqueKeysWithValues: document.beds.map { key, bed in
            guard bed.resource.hasSuffix(".m4a"), bed.loopStartFrame >= 0, bed.loopFrames > 0,
                  bed.gain > 0 else { throw ParseError.invalidBed(key) }
            let region = MusicLoopRegion(startFrame: bed.loopStartFrame, frameCount: bed.loopFrames)
            return (key, Bed(resource: bed.resource, region: region, gain: bed.gain))
        })
    }

    private static func isPlayable(_ take: Take) -> Bool {
        if take.resource.hasSuffix(".caf") {
            return take.startFrame == nil && take.frames == nil
        }
        guard take.resource.hasSuffix(".m4a"), let start = take.startFrame,
              let frames = take.frames else { return false }
        return start >= 0 && frames > 0
    }

    /// The bundle's catalog; empty, with one log line, when it cannot be read.
    static func load(from bundle: Bundle) -> SoundCatalog {
        do {
            guard let url = bundle.url(forResource: "AudioManifest", withExtension: "json") else {
                throw ParseError.missingManifest
            }
            return try SoundCatalog(json: Data(contentsOf: url))
        } catch {
            print("[AudioEngine] Sound catalog unavailable, sound effects are silent: \(error)")
            return .empty
        }
    }
}

/// Picks a take per key from a seeded generator, never the same take of a key
/// twice in a row.
struct TakePicker {
    private var random: SplitMix64
    private var lastIndex: [String: Int] = [:]

    init(seed: UInt64) {
        random = SplitMix64(seed: seed)
    }

    mutating func next(key: String, count: Int) -> Int {
        precondition(count >= 1, "TakePicker: \(key) has no take")
        guard count > 1 else { return 0 }
        let index: Int
        if let last = lastIndex[key] {
            let draw = Int(random.next() % UInt64(count - 1))
            index = draw >= last ? draw + 1 : draw
        } else {
            index = Int(random.next() % UInt64(count))
        }
        lastIndex[key] = index
        return index
    }
}

/// One key's decoded takes, in the voice-pool format with the gain applied.
final class LoadedSound: @unchecked Sendable {
    let takes: [AVAudioPCMBuffer]
    let retriggerTicks: UInt64

    init(takes: [AVAudioPCMBuffer], retriggerTicks: UInt64) {
        self.takes = takes
        self.retriggerTicks = retriggerTicks
    }
}
