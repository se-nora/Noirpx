/// Killed-record rules a streamed run save checks
/// (`StreamedRunSaveLimits.validateKilledSpawns`): the number of entries, and
/// each entry's chunk, plan index and uniqueness.
public enum StreamedRunKilledSpawnField: String, CaseIterable, Equatable, Sendable {
    case count, chunk, planIndex, duplicate
}
