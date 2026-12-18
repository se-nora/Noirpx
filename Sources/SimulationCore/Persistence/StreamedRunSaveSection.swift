/// Sections of a streamed run save (`StreamedRunCodec`), in file order.
public enum StreamedRunSaveSection: Equatable, Hashable, Sendable {
    case header, run, character, vitals, commands, brush, resident, store, flows
}
