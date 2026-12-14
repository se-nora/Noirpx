#if os(macOS)
import Darwin

/// The process's physical footprint as the kernel's ledger counts it (the
/// figure Activity Monitor calls "Memory"), and the highest it has been.
struct MemoryFootprint: Equatable {
    let currentBytes: Int
    let peakBytes: Int

    enum ReadError: Error, Equatable, CustomStringConvertible {
        case kernel(kern_return_t)
        case truncated(count: mach_msg_type_number_t, needed: mach_msg_type_number_t)
        case notPositive(current: UInt64, peak: Int64)

        var description: String {
            switch self {
            case .kernel(let code):
                return "task_info(TASK_VM_INFO) failed: \(String(cString: mach_error_string(code))) (\(code))"
            case .truncated(let count, let needed):
                return "task_info(TASK_VM_INFO) returned \(count) words; the peak footprint needs \(needed)"
            case .notPositive(let current, let peak):
                return "task_info(TASK_VM_INFO) returned a footprint of \(current) bytes and a peak of \(peak) bytes"
            }
        }
    }

    /// `task_info` for `TASK_VM_INFO`: fills the words and lowers the count to
    /// what it filled.
    typealias TaskInfoCall = (UnsafeMutablePointer<integer_t>,
                              UnsafeMutablePointer<mach_msg_type_number_t>) -> kern_return_t

    static func kernelTaskInfo(_ words: UnsafeMutablePointer<integer_t>,
                               _ count: UnsafeMutablePointer<mach_msg_type_number_t>) -> kern_return_t {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), words, count)
    }

    static let fullCount = mach_msg_type_number_t(
        MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)

    /// The words a reply needs to reach the end of the 64-bit peak field. Older
    /// revisions of the struct stop before it.
    static let requiredCount: mach_msg_type_number_t = MemoryLayout<task_vm_info_data_t>
        .offset(of: \.ledger_phys_footprint_peak)
        .map { mach_msg_type_number_t(($0 + MemoryLayout<Int64>.size) / MemoryLayout<natural_t>.size) }
        ?? fullCount

    static func read(taskInfo: TaskInfoCall = kernelTaskInfo) throws -> MemoryFootprint {
        var info = task_vm_info_data_t()
        var count = fullCount
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(fullCount)) {
                taskInfo($0, &count)
            }
        }
        guard result == KERN_SUCCESS else { throw ReadError.kernel(result) }
        guard count >= requiredCount else { throw ReadError.truncated(count: count, needed: requiredCount) }
        guard info.phys_footprint > 0, info.ledger_phys_footprint_peak > 0,
              let current = Int(exactly: info.phys_footprint),
              let peak = Int(exactly: info.ledger_phys_footprint_peak) else {
            throw ReadError.notPositive(current: info.phys_footprint, peak: info.ledger_phys_footprint_peak)
        }
        return MemoryFootprint(currentBytes: current, peakBytes: peak)
    }
}
#endif
