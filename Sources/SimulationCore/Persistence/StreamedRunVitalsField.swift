/// Vitals rules a streamed run save checks (`StreamedRunSaveLimits`): the
/// saved health, outcome and causes, and that a dead run queues no writes.
public enum StreamedRunVitalsField: String, CaseIterable, Equatable, Sendable {
    case health, outcome, causeOfDeath, lastDamageCause, queuedWrites
}
