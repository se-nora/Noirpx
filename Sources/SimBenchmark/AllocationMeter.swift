/// Heap-allocation counter for `SimBenchmark --allocations`.
///
/// The meter installs a hook into libmalloc's `malloc_logger` slot, which the
/// allocator calls on every malloc, calloc, realloc and free in the process. It
/// counts the events that allocate (`malloc`, `calloc`, `realloc` = 1 each;
/// `free` = 0) inside a `count` window, split into the thread that opened the
/// window and every other thread. The slot has no public header and no stable
/// contract, so the meter calibrates itself against a closure with a known
/// allocation count on installation and before results are printed; a meter that
/// cannot install or calibrate throws instead of reporting zeros.
///
/// The hook runs inside the allocator, so it must not allocate: it touches only
/// the file-private atomics below, never a String, Array, class reference, lock
/// or error. Measurement code stays in this executable; `SimulationCore` does not
/// know it exists.

import Darwin
import Synchronization

/// Allocations counted inside one `AllocationMeter.count` window.
struct AllocationCount: Equatable {
    /// Allocations made on the thread that opened the window.
    var callingThread: UInt64
    /// Allocations made on every other thread while the window was open.
    var otherThreads: UInt64
    /// Allocations made on any thread while the window was open.
    var total: UInt64 { callingThread + otherThreads }
}

/// Why the meter cannot count; SimBenchmark prints the description and exits 1.
enum AllocationMeterError: Error, Equatable, CustomStringConvertible {
    /// libmalloc exports no `malloc_logger` slot on this system.
    case loggerSymbolMissing
    /// Another logger (MallocStackLogging, Instruments, another tool) holds the
    /// slot; the meter never chains or overwrites it.
    case loggerAlreadyInstalled
    /// Another meter is installed in this process.
    case meterAlreadyActive
    /// `count` or `verifyCalibration` on a meter after `remove()`.
    case meterRemoved
    /// The calibration closure was not counted exactly.
    case calibrationMismatch(expected: UInt64, observed: UInt64)

    var description: String {
        let cause: String
        switch self {
        case .loggerSymbolMissing:
            cause = "libmalloc exports no malloc_logger slot"
        case .loggerAlreadyInstalled:
            cause = "another malloc logger is installed (MallocStackLogging or a profiler)"
        case .meterAlreadyActive:
            cause = "another allocation meter is active in this process"
        case .meterRemoved:
            cause = "the meter was removed"
        case .calibrationMismatch(let expected, let observed):
            cause = "calibration counted \(observed) allocations, expected \(expected)"
        }
        return "allocation meter: \(cause); no allocation counts were printed"
    }
}

/// libmalloc's `malloc_logger_t`: event type, zone, two arguments, result and
/// frames to skip.
typealias MallocLogger = @convention(c) (UInt32, UInt, UInt, UInt, UInt, UInt32) -> Void

/// The address of libmalloc's `malloc_logger` slot, or nil when it is not
/// exported. `RTLD_DEFAULT` is the macro `((void *) -2)`, which Swift does not
/// import.
func mallocLoggerSlot() -> UnsafeMutablePointer<MallocLogger?>? {
    dlsym(UnsafeMutableRawPointer(bitPattern: -2), "malloc_logger")?
        .assumingMemoryBound(to: MallocLogger?.self)
}

// The hook is a C function pointer and cannot capture, so its state lives in
// file-private atomics.
private let meterActive = Atomic<Bool>(false)
private let countingEnabled = Atomic<Bool>(false)
private let ownerThread = Atomic<UInt>(0)
private let ownerCount = Atomic<UInt64>(0)
private let otherCount = Atomic<UInt64>(0)

private func currentThreadIdentifier() -> UInt {
    UInt(bitPattern: pthread_self())
}

/// The installed hook. Called by libmalloc on every allocator event of every
/// thread while installed; must not allocate.
private func recordAllocatorEvent(type: UInt32, zone: UInt, firstArgument: UInt, secondArgument: UInt,
                                  result: UInt, skippedFrames: UInt32) {
    guard AllocationMeter.countsEvent(type: type), countingEnabled.load(ordering: .acquiring) else {
        return
    }
    if currentThreadIdentifier() == ownerThread.load(ordering: .relaxed) {
        ownerCount.wrappingAdd(1, ordering: .relaxed)
    } else {
        otherCount.wrappingAdd(1, ordering: .relaxed)
    }
}

/// Counts heap allocations made while a closure runs. One meter at a time per
/// process; create it, `count` on the creating thread, then `remove()` (deinit
/// removes it too).
final class AllocationMeter {
    /// `MALLOC_LOG_TYPE_ALLOCATE`: set for malloc, calloc and realloc, clear for
    /// free and VM events.
    static let allocateEventFlag: UInt32 = 2
    /// Allocations the calibration closure makes: four arrays, one malloc and
    /// one realloc.
    static let calibrationAllocationCount: UInt64 = 6

    /// Whether a logger event of `type` is an allocation.
    static func countsEvent(type: UInt32) -> Bool {
        type & allocateEventFlag != 0
    }

    private let slot: UnsafeMutablePointer<MallocLogger?>
    /// True only while this instance's hook is in the slot, so removing an old
    /// meter never uninstalls a newer one.
    private var installed = false

    /// Installs the hook and calibrates it.
    /// - Throws: `AllocationMeterError` when another meter is active, the slot
    ///   is missing or taken, or the calibration closure is not counted exactly.
    init() throws {
        guard meterActive.compareExchange(expected: false, desired: true,
                                          ordering: .acquiringAndReleasing).exchanged else {
            throw AllocationMeterError.meterAlreadyActive
        }
        guard let slot = mallocLoggerSlot() else {
            meterActive.store(false, ordering: .releasing)
            throw AllocationMeterError.loggerSymbolMissing
        }
        guard slot.pointee == nil else {
            meterActive.store(false, ordering: .releasing)
            throw AllocationMeterError.loggerAlreadyInstalled
        }
        self.slot = slot

        // Run the hook through both branches before it is installed, so any
        // one-time initialization it needs (globals, metadata in Debug) happens
        // outside the allocator.
        let hook: MallocLogger = recordAllocatorEvent
        countingEnabled.store(true, ordering: .releasing)
        ownerThread.store(currentThreadIdentifier(), ordering: .relaxed)
        hook(Self.allocateEventFlag, 0, 0, 0, 0, 0)
        ownerThread.store(0, ordering: .relaxed)
        hook(Self.allocateEventFlag, 0, 0, 0, 0, 0)
        countingEnabled.store(false, ordering: .releasing)
        ownerCount.store(0, ordering: .relaxed)
        otherCount.store(0, ordering: .relaxed)

        ownerThread.store(currentThreadIdentifier(), ordering: .relaxed)
        slot.pointee = hook
        installed = true
        do {
            try verifyCalibration()
        } catch {
            remove()
            throw error
        }
    }

    deinit {
        remove()
    }

    /// Runs `body` and returns the allocations made meanwhile. The window closes
    /// when `body` returns or throws. Call only on the thread that created the
    /// meter.
    /// - Throws: `AllocationMeterError.meterRemoved` after `remove()`, or what
    ///   `body` throws.
    func count(_ body: () throws -> Void) throws -> AllocationCount {
        guard installed else {
            throw AllocationMeterError.meterRemoved
        }
        precondition(currentThreadIdentifier() == ownerThread.load(ordering: .relaxed),
                     "AllocationMeter.count runs on the thread that created the meter")
        ownerCount.store(0, ordering: .relaxed)
        otherCount.store(0, ordering: .relaxed)
        do {
            countingEnabled.store(true, ordering: .releasing)
            defer { countingEnabled.store(false, ordering: .releasing) }
            try body()
        }
        return AllocationCount(callingThread: ownerCount.load(ordering: .acquiring),
                               otherThreads: otherCount.load(ordering: .acquiring))
    }

    /// Counts a closure that makes `calibrationAllocationCount` allocations on
    /// this thread, after one uncounted run of it.
    /// - Throws: `.meterRemoved` after `remove()`, `.calibrationMismatch` when
    ///   the count differs.
    func verifyCalibration() throws {
        guard installed else {
            throw AllocationMeterError.meterRemoved
        }
        let sink = CalibrationSink()
        sink.fill()
        sink.release()
        let observed = try count { sink.fill() }.callingThread
        sink.release()
        guard observed == Self.calibrationAllocationCount else {
            throw AllocationMeterError.calibrationMismatch(expected: Self.calibrationAllocationCount,
                                                           observed: observed)
        }
    }

    /// Uninstalls the hook if this meter installed it. Idempotent.
    func remove() {
        guard installed else {
            return
        }
        installed = false
        slot.pointee = nil
        countingEnabled.store(false, ordering: .releasing)
        meterActive.store(false, ordering: .releasing)
    }
}

/// Holds what the calibration closure allocates, so the optimizer cannot drop
/// the allocations, and reads it back when released.
private final class CalibrationSink {
    private static let arrayCount = 4
    private static let arrayLength = 24
    private static let rawLength = 64
    private static let reallocatedLength = 8_192

    private var arrays: [[UInt8]] = []
    private var raw: UnsafeMutableRawPointer?

    init() {
        arrays.reserveCapacity(Self.arrayCount)
    }

    /// Four array buffers, one malloc and one realloc.
    ///
    /// No `for`-in in counted code: at -Onone each iteration makes one counted
    /// heap allocation (measured), which would break exact calibration in Debug.
    func fill() {
        var index = 0
        while index < Self.arrayCount {
            arrays.append([UInt8](repeating: UInt8(truncatingIfNeeded: index), count: Self.arrayLength))
            index += 1
        }
        raw = malloc(Self.rawLength)
        raw = realloc(raw, Self.reallocatedLength)
    }

    /// Reads the arrays back and frees everything `fill` allocated.
    func release() {
        let byteSum = arrays.reduce(0) { sum, array in sum + array.reduce(0) { $0 + Int($1) } }
        precondition(byteSum == (0..<Self.arrayCount).reduce(0, +) * Self.arrayLength,
                     "calibration arrays hold unexpected bytes")
        precondition(raw != nil, "calibration realloc failed")
        arrays.removeAll(keepingCapacity: true)
        free(raw)
        raw = nil
    }
}
