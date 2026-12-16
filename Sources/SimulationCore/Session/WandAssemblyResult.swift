/// Outcome of `CaveRun.assembleWand`. A refusal leaves the run unchanged.
public enum WandAssemblyResult: Equatable, Sendable {
    case assembled
    case refused(WandAssemblyRefusal)
}
