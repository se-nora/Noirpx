import Foundation

/// Errors produced by the GamePersistence save store.
public enum SaveStoreError: Error, Sendable {
    case invalidSlot(Int)
    case writeFailed(Error)
    case readFailed(Error)
    case jsonEncodeFailed(Error)
    case jsonDecodeFailed(Error)
    case missingFile(String)
    case corruptedSave
}