/// Sections of a streamed run save (`StreamedRunCodec`), in file order.
public enum StreamedRunSaveSection: Equatable, Hashable, Sendable {
    case header, run, character, vitals, wand, commands, brush, resident, store, flows, debris, gold, killed
}
