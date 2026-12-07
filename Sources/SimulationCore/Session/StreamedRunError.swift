/// Why a streamed run could not start.
public enum StreamedRunError: Error, Equatable {
    /// The start's depth or band is outside its accepted range.
    case invalidStart(StreamedRun.Start)
}
