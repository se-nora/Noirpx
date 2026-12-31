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
/// The meter also sums the requested bytes and, after
/// `verifyChunkArrayCalibration`, classifies chunk arrays: a "chunk-array
/// allocation" is an allocation whose requested size equals, exactly, the
/// calibrated size of a chunk array (`[Material]`, `[ThermalCellState]` or
/// `[Int32]` of `cellCount` elements), on any thread.
///
/// The meter also records the requested sizes of the first
/// `recordedSizeCapacity` allocations a window makes on the owning thread, in
/// order, into a buffer allocated before the hook is installed.
///
/// The hook runs inside the allocator, so it must not allocate: it touches only
/// the file-private atomics below and that buffer, never a String, Array, class
/// reference, lock or error. Measurement code stays in this executable; `SimulationCore` does not
/// know it exists.

import Darwin
import SimulationCore
import Synchronization

/// Allocations counted inside one `AllocationMeter.count` window.
struct AllocationCount: Equatable {
    /// Allocations made on the thread that opened the window.
    var callingThread: UInt64
    /// Allocations made on every other thread while the window was open.
    var otherThreads: UInt64
    /// Allocations made on any thread while the window was open.
    var total: UInt64 { callingThread + otherThreads }
    /// Requested bytes of all those allocations (for `realloc`, the new size).
    var bytes: UInt64
    /// Chunk-array allocations among them; 0 until the meter has run
    /// `verifyChunkArrayCalibration`.
    var watchedAllocations: UInt64
    /// Requested bytes of the chunk-array allocations.
    var watchedBytes: UInt64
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
    /// Chunk arrays do not allocate the way classification assumes.
    case chunkArrayCalibrationMismatch(String)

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
        case .chunkArrayCalibrationMismatch(let detail):
            cause = "chunk array calibration: \(detail)"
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
private let allocatedBytes = Atomic<UInt64>(0)
private let watchedCount = Atomic<UInt64>(0)
private let watchedByteCount = Atomic<UInt64>(0)
/// Calibrated requested sizes of the three chunk arrays; 0 matches nothing.
private let watchedCellsSize = Atomic<UInt>(0)
private let watchedThermalSize = Atomic<UInt>(0)
private let watchedInt32Size = Atomic<UInt>(0)
/// The installed meter's buffer for the requested sizes of the owning thread's
/// first allocations of a window, as an address (0 while no meter is
/// installed), and how many sizes it holds. The meter stores both before it
/// installs the hook and clears them after removing it; only the owning thread
/// writes the buffer, from the hook.
private let recordedSizesAddress = Atomic<UInt>(0)
private let recordedSizeLimit = Atomic<UInt64>(0)
/// `MALLOC_LOG_TYPE_DEALLOCATE`: set together with the allocate flag for
/// `realloc`, whose new size is then the second argument.
private let deallocateEventFlag: UInt32 = 4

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
    let size = type & deallocateEventFlag == 0 ? firstArgument : secondArgument
    allocatedBytes.wrappingAdd(UInt64(size), ordering: .relaxed)
    if size != 0, size == watchedCellsSize.load(ordering: .relaxed)
        || size == watchedThermalSize.load(ordering: .relaxed)
        || size == watchedInt32Size.load(ordering: .relaxed) {
        watchedCount.wrappingAdd(1, ordering: .relaxed)
        watchedByteCount.wrappingAdd(UInt64(size), ordering: .relaxed)
    }
    if currentThreadIdentifier() == ownerThread.load(ordering: .relaxed) {
        let index = ownerCount.wrappingAdd(1, ordering: .relaxed).oldValue
        if index < recordedSizeLimit.load(ordering: .relaxed),
           let sizes = UnsafeMutablePointer<UInt>(bitPattern: recordedSizesAddress.load(ordering: .relaxed)) {
            sizes[Int(index)] = size
        }
    } else {
        otherCount.wrappingAdd(1, ordering: .relaxed)
    }
}

private func resetWindowCounters() {
    ownerCount.store(0, ordering: .relaxed)
    otherCount.store(0, ordering: .relaxed)
    allocatedBytes.store(0, ordering: .relaxed)
    watchedCount.store(0, ordering: .relaxed)
    watchedByteCount.store(0, ordering: .relaxed)
}

private func setWatchedSizes(cells: UInt, thermal: UInt, int32: UInt) {
    watchedCellsSize.store(cells, ordering: .relaxed)
    watchedThermalSize.store(thermal, ordering: .relaxed)
    watchedInt32Size.store(int32, ordering: .relaxed)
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

    /// How many requested sizes of the owning thread one window records: the
    /// first ones, in allocation order.
    let recordedSizeCapacity: Int

    private let slot: UnsafeMutablePointer<MallocLogger?>
    /// True only while this instance's hook is in the slot, so removing an old
    /// meter never uninstalls a newer one.
    private var installed = false
    /// This meter's buffer of `recordedSizeCapacity` sizes, allocated before
    /// the hook is installed so the hook never allocates.
    private let recordedSizeBuffer: UnsafeMutablePointer<UInt>

    /// Installs the hook and calibrates it.
    /// - Parameter recordedSizeCapacity: how many of the owning thread's
    ///   requested sizes a window records; at least 1.
    /// - Throws: `AllocationMeterError` when another meter is active, the slot
    ///   is missing or taken, or the calibration closure is not counted exactly.
    init(recordedSizeCapacity: Int = 8) throws {
        precondition(recordedSizeCapacity > 0, "a meter records at least one size")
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
        self.recordedSizeCapacity = recordedSizeCapacity
        recordedSizeBuffer = UnsafeMutablePointer<UInt>.allocate(capacity: recordedSizeCapacity)
        recordedSizeBuffer.initialize(repeating: 0, count: recordedSizeCapacity)
        recordedSizesAddress.store(UInt(bitPattern: recordedSizeBuffer), ordering: .relaxed)
        recordedSizeLimit.store(UInt64(recordedSizeCapacity), ordering: .relaxed)

        // Run the hook through both branches before it is installed, so any
        // one-time initialization it needs (globals, metadata in Debug) happens
        // outside the allocator.
        let hook: MallocLogger = recordAllocatorEvent
        // A size of 1, watched in the first call, reaches every global.
        countingEnabled.store(true, ordering: .releasing)
        ownerThread.store(currentThreadIdentifier(), ordering: .relaxed)
        setWatchedSizes(cells: 1, thermal: 0, int32: 0)
        hook(Self.allocateEventFlag, 0, 1, 0, 0, 0)
        ownerThread.store(0, ordering: .relaxed)
        setWatchedSizes(cells: 0, thermal: 0, int32: 0)
        hook(Self.allocateEventFlag, 0, 1, 0, 0, 0)
        countingEnabled.store(false, ordering: .releasing)
        resetWindowCounters()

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
        recordedSizeBuffer.deallocate()
    }

    /// How many requested sizes the last closed window recorded on the owning
    /// thread: its allocation count, at most `recordedSizeCapacity`.
    var recordedSizeCount: Int {
        Int(min(ownerCount.load(ordering: .acquiring), UInt64(recordedSizeCapacity)))
    }

    /// True when the last closed window made more allocations on the owning
    /// thread than `recordedSizeCapacity`, so `recordedSizes` holds only the
    /// first ones.
    var recordedSizesTruncated: Bool {
        ownerCount.load(ordering: .acquiring) > UInt64(recordedSizeCapacity)
    }

    /// The requested sizes of the last closed window's first allocations on
    /// the owning thread, in order. Allocates: read it outside a window.
    var recordedSizes: [UInt] {
        Array(UnsafeBufferPointer(start: recordedSizeBuffer, count: recordedSizeCount))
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
        resetWindowCounters()
        do {
            countingEnabled.store(true, ordering: .releasing)
            defer { countingEnabled.store(false, ordering: .releasing) }
            try body()
        }
        return AllocationCount(callingThread: ownerCount.load(ordering: .acquiring),
                               otherThreads: otherCount.load(ordering: .acquiring),
                               bytes: allocatedBytes.load(ordering: .acquiring),
                               watchedAllocations: watchedCount.load(ordering: .acquiring),
                               watchedBytes: watchedByteCount.load(ordering: .acquiring))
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

    /// Learns the exact requested size of each chunk array of `cellCount`
    /// elements and starts counting allocations of those sizes as chunk
    /// arrays. Fails closed unless fresh arrays and copy-on-write copies of
    /// them request those same sizes and near-miss arrays do not match.
    /// - Throws: `.meterRemoved` after `remove()`,
    ///   `.chunkArrayCalibrationMismatch` on any deviation; nothing is then
    ///   counted as a chunk array.
    func verifyChunkArrayCalibration(cellCount: Int) throws {
        guard installed else {
            throw AllocationMeterError.meterRemoved
        }
        setWatchedSizes(cells: 0, thermal: 0, int32: 0)
        let cellsSize = try requestedSize(of: Material.empty, count: cellCount)
        let thermalSize = try requestedSize(of: ThermalCellState(), count: cellCount)
        let int32Size = try requestedSize(of: Int32(0), count: cellCount)
        let total = cellsSize + thermalSize + int32Size
        setWatchedSizes(cells: cellsSize, thermal: thermalSize, int32: int32Size)
        do {
            let sink = ChunkArraySink()
            let fresh = try count { sink.fill(cellCount: cellCount) }
            try expectChunkArrays(fresh, count: 3, bytes: total, step: "fresh arrays")
            let copied = try count { sink.copyOnWrite() }
            try expectChunkArrays(copied, count: 3, bytes: total, step: "copy-on-write copies")
            let nearMisses = try count { sink.fillNearMisses(cellCount: cellCount) }
            try expectChunkArrays(nearMisses, count: 0, bytes: 0, step: "near-miss arrays")
            withExtendedLifetime(sink) {}
        } catch {
            setWatchedSizes(cells: 0, thermal: 0, int32: 0)
            throw error
        }
    }

    /// The size one array of `count` copies of `value` requests.
    private func requestedSize<Element>(of value: Element, count elementCount: Int) throws -> UInt {
        // One uncounted array first, so type metadata is not counted.
        var array = [Element](repeating: value, count: elementCount)
        withExtendedLifetime(array) {}
        array = []
        let observed = try count { array = [Element](repeating: value, count: elementCount) }
        let size = recordedSizeBuffer[0]
        withExtendedLifetime(array) {}
        let payload = MemoryLayout<Element>.stride * elementCount
        guard observed.callingThread == 1, size >= payload, size <= payload + 64 else {
            throw AllocationMeterError.chunkArrayCalibrationMismatch(
                "one [\(Element.self)] of \(elementCount) made \(observed.callingThread) allocations, " +
                    "the first of \(size) bytes")
        }
        return size
    }

    private func expectChunkArrays(_ observed: AllocationCount, count: UInt64, bytes: UInt, step: String) throws {
        guard observed.watchedAllocations == count, observed.watchedBytes == UInt64(bytes) else {
            throw AllocationMeterError.chunkArrayCalibrationMismatch(
                "\(step) counted \(observed.watchedAllocations) chunk arrays of \(observed.watchedBytes) bytes, " +
                    "expected \(count) of \(bytes) bytes")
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
        setWatchedSizes(cells: 0, thermal: 0, int32: 0)
        recordedSizeLimit.store(0, ordering: .relaxed)
        recordedSizesAddress.store(0, ordering: .relaxed)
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

/// Holds what chunk array calibration allocates, so the optimizer cannot drop
/// the allocations.
private final class ChunkArraySink {
    private var cells: [Material] = []
    private var thermalStates: [ThermalCellState] = []
    private var velocities: [Int32] = []
    private var cellsCopy: [Material] = []
    private var thermalStatesCopy: [ThermalCellState] = []
    private var velocitiesCopy: [Int32] = []
    private var shorter: [Int32] = []
    private var longer: [Material] = []

    func fill(cellCount: Int) {
        cells = [Material](repeating: .empty, count: cellCount)
        thermalStates = [ThermalCellState](repeating: ThermalCellState(), count: cellCount)
        velocities = [Int32](repeating: 0, count: cellCount)
    }

    /// Copies the three filled arrays the way a write to a shared chunk does.
    func copyOnWrite() {
        cellsCopy = cells
        cellsCopy[0] = .solid
        thermalStatesCopy = thermalStates
        thermalStatesCopy[0].temperature = 1
        velocitiesCopy = velocities
        velocitiesCopy[0] = 1
    }

    func fillNearMisses(cellCount: Int) {
        shorter = [Int32](repeating: 0, count: cellCount / 2)
        longer = [Material](repeating: .empty, count: cellCount + 64)
    }
}
