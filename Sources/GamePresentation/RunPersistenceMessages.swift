import Foundation
import GamePersistence
import SimulationCore

/// What a run persistence request was doing when it failed.
public enum RunPersistenceOperation: Equatable, Sendable, CaseIterable {
    case load
    case save
    case delete
}

/// Status-line text for a failed load, save or delete. Pure. Every message is
/// ASCII (`BitmapFont.normalize` leaves it unchanged) and at most 48
/// characters for slots 1 to 3, and `localizedDescription` is never shown: it carries type
/// names, codes and typographic characters the bitmap font cannot draw.
public enum RunPersistenceMessages {
    /// What went wrong, independent of the operation that met it.
    private enum Cause {
        case damagedContent
        case otherGameVersion
        case emptySlot
        case unreadable
        case unwritable
        case refused(RunSaveRefusal)
        case unknown
    }

    public static func message(operation: RunPersistenceOperation, slot: Int, error: any Error) -> String {
        let cause = classify(error)
        switch operation {
        case .load:
            switch cause {
            case .damagedContent: return "Slot \(slot): save is damaged"
            case .otherGameVersion: return "Slot \(slot): save is from another game version"
            case .emptySlot: return "Slot \(slot) is empty"
            case .unreadable, .unwritable, .refused, .unknown: return "Slot \(slot): could not read the save"
            }
        case .save:
            switch cause {
            case .refused(let refusal): return "Save failed: \(refusal.playerText)"
            case .damagedContent, .otherGameVersion, .emptySlot, .unreadable, .unwritable, .unknown:
                return "Save failed: could not write the file"
            }
        case .delete:
            return "Slot \(slot): could not delete the save"
        }
    }

    private static func classify(_ error: any Error) -> Cause {
        if let saveError = error as? SaveError {
            // `RunLoadFailureKind` switches over every `SaveError` case without
            // a `default`, so a new case is classified there first.
            switch RunLoadFailureKind(saveError) {
            case .damagedContent: return .damagedContent
            case .notContent: return .otherGameVersion
            }
        }
        if let storeError = error as? SaveStoreError {
            switch storeError {
            case .corruptedSave, .jsonDecodeFailed: return .damagedContent
            case .missingFile: return .emptySlot
            case .readFailed: return .unreadable
            case .writeFailed, .jsonEncodeFailed: return .unwritable
            case .invalidSlot: return .unknown
            }
        }
        if let refusal = error as? RunSaveRefusal {
            switch refusal {
            case .hardcore, .sanctuary, .noActiveRun: return .refused(refusal)
            }
        }
        return .unknown
    }
}
