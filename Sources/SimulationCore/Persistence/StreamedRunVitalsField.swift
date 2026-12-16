/// Vitals rules a streamed run save checks (`StreamedRunSaveLimits`): the
/// saved health, outcome and causes, that a dead run queues no writes, and
/// that only existing sanctuary rooms are marked used.
public enum StreamedRunVitalsField: String, CaseIterable, Equatable, Sendable {
    case health, outcome, causeOfDeath, lastDamageCause, queuedWrites, usedSanctuaries
}
