import Dispatch
import Metal
import Synchronization

/// Bounds how many frames the renderer has committed and the GPU has not yet
/// completed. A frame takes a permit before it builds anything and gives it
/// back when its command buffer completes, or right away when it never
/// commits. The completed handler signals on Metal's thread, so a main thread
/// blocked in `waitUntilCompleted` never stalls a release.
final class FrameInFlightGate: Sendable {
    private struct Counts {
        var inFlight = 0
        var peakInFlight = 0
        var acquired = 0
        var released = 0
    }

    let limit: Int
    private let semaphore: DispatchSemaphore
    private let counts = Mutex(Counts())

    init(limit: Int) {
        precondition(limit > 0, "A frame gate needs at least one permit")
        self.limit = limit
        semaphore = DispatchSemaphore(value: limit)
    }

    /// Blocks while `limit` frames are in flight, then hands out a permit.
    func acquire() -> FramePermit {
        semaphore.wait()
        counts.withLock { state in
            state.acquired += 1
            state.inFlight += 1
            state.peakInFlight = max(state.peakInFlight, state.inFlight)
        }
        return FramePermit(gate: self)
    }

    fileprivate func release() {
        counts.withLock { state in
            state.released += 1
            state.inFlight -= 1
        }
        semaphore.signal()
    }

    var inFlightCount: Int { counts.withLock { $0.inFlight } }
    var peakInFlightCount: Int { counts.withLock { $0.peakInFlight } }
    var acquiredCount: Int { counts.withLock { $0.acquired } }
    var releasedCount: Int { counts.withLock { $0.released } }
}

/// One frame's claim on a `FrameInFlightGate`, spent exactly once: by
/// `commit(_:)` when the frame reaches the GPU, otherwise by
/// `releaseIfUnused()`, which callers `defer` right after acquiring.
/// Main thread only.
final class FramePermit {
    private let gate: FrameInFlightGate
    private var isSpent = false

    fileprivate init(gate: FrameInFlightGate) {
        self.gate = gate
    }

    /// Commits `commandBuffer`; its completed handler returns the permit. The
    /// handler holds only the gate, which therefore outlives the renderer
    /// until every committed frame has completed.
    func commit(_ commandBuffer: MTLCommandBuffer) {
        precondition(!isSpent, "A frame permit was spent twice")
        isSpent = true
        commandBuffer.addCompletedHandler { [gate] _ in gate.release() }
        commandBuffer.commit()
    }

    /// Returns the permit unless `commit(_:)` already spent it.
    func releaseIfUnused() {
        guard !isSpent else { return }
        isSpent = true
        gate.release()
    }
}

/// The per-frame Metal resources of the lit draw path.
enum LightingFrameResource: CaseIterable {
    case materialTexture, witchTexture, hatTexture, lightTexture, hudTexture, attenuationTexture, glintTexture
    case figureAtlasTexture
    case lightBuffer, tileOffsetsBuffer, tileIndicesBuffer, figureInstanceBuffer

    var isTexture: Bool {
        switch self {
        case .materialTexture, .witchTexture, .hatTexture, .lightTexture, .hudTexture, .attenuationTexture,
             .glintTexture, .figureAtlasTexture: true
        case .lightBuffer, .tileOffsetsBuffer, .tileIndicesBuffer, .figureInstanceBuffer: false
        }
    }
}

/// Reuses the lit path's textures and buffers from `slotCount` slots, one
/// slot per committed lit frame in turn. With a `FrameInFlightGate` of
/// `slotCount` permits, the frame that last committed a slot has completed
/// before the slot comes round again: buffers on one queue complete in commit
/// order, and at most `slotCount - 1` other frames are out while a frame holds
/// its permit. Main thread only.
final class LightingFrameRing {
    private struct Slot {
        var textures: [LightingFrameResource: MTLTexture] = [:]
        var buffers: [LightingFrameResource: MTLBuffer] = [:]
        /// The last command buffer committed with this slot's resources.
        weak var lastCommandBuffer: (any MTLCommandBuffer)?
    }

    let slotCount: Int
    /// The slot the current lit frame draws from; advances only on commit, so
    /// an uncommitted frame leaves its slot to the next lit frame.
    private(set) var slotIndex = 0
    /// Textures and buffers created so far, across all slots.
    private(set) var resourceCreationCount = 0
    /// Frames that began on a slot whose last command buffer had not finished.
    /// Stays zero while the gate bounds frames in flight.
    private(set) var slotReusedWhileBusyCount = 0
    /// Test seam: the ring returns nil for this resource.
    var failingResourceForTesting: LightingFrameResource?

    private let device: MTLDevice
    private var slots: [Slot]

    init(device: MTLDevice, slotCount: Int) {
        precondition(slotCount > 0, "A frame ring needs at least one slot")
        self.device = device
        self.slotCount = slotCount
        slots = Array(repeating: Slot(), count: slotCount)
    }

    /// Called once per lit frame before its resources are requested.
    func beginFrame() {
        guard let last = slots[slotIndex].lastCommandBuffer else { return }
        if last.status != .completed && last.status != .error {
            slotReusedWhileBusyCount += 1
        }
    }

    /// The current slot's texture for `resource`, recreated unless its size,
    /// pixel format and usage all match.
    func texture(_ resource: LightingFrameResource, width: Int, height: Int,
                 pixelFormat: MTLPixelFormat, usage: MTLTextureUsage) -> MTLTexture? {
        precondition(resource.isTexture, "\(resource) is a buffer")
        guard failingResourceForTesting != resource else { return nil }
        if let texture = slots[slotIndex].textures[resource], texture.width == width, texture.height == height,
           texture.pixelFormat == pixelFormat, texture.usage == usage {
            return texture
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: pixelFormat, width: width, height: height, mipmapped: false
        )
        descriptor.usage = usage
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        resourceCreationCount += 1
        slots[slotIndex].textures[resource] = texture
        return texture
    }

    /// The current slot's shared buffer for `resource` holding a copy of
    /// `values`; nil when `values` is empty or Metal cannot allocate it. A
    /// buffer grows to the next power of two of at least 256 bytes and never
    /// shrinks; bytes past `values` are left from earlier frames.
    func buffer<Element>(_ resource: LightingFrameResource, holding values: [Element]) -> MTLBuffer? {
        precondition(!resource.isTexture, "\(resource) is a texture")
        guard failingResourceForTesting != resource else { return nil }
        return values.withUnsafeBytes { bytes -> MTLBuffer? in
            guard let baseAddress = bytes.baseAddress, bytes.count > 0 else { return nil }
            let buffer: MTLBuffer
            if let existing = slots[slotIndex].buffers[resource], existing.length >= bytes.count {
                buffer = existing
            } else {
                guard let created = device.makeBuffer(length: Self.bufferLength(holding: bytes.count),
                                                      options: .storageModeShared) else { return nil }
                resourceCreationCount += 1
                slots[slotIndex].buffers[resource] = created
                buffer = created
            }
            buffer.contents().copyMemory(from: baseAddress, byteCount: bytes.count)
            return buffer
        }
    }

    /// Records `commandBuffer` as the current slot's last use and moves to the
    /// next slot.
    func didCommit(_ commandBuffer: MTLCommandBuffer) {
        slots[slotIndex].lastCommandBuffer = commandBuffer
        slotIndex = (slotIndex + 1) % slotCount
    }

    /// The smallest power of two of at least 256 that holds `byteCount` bytes.
    static func bufferLength(holding byteCount: Int) -> Int {
        var length = 256
        while length < byteCount { length *= 2 }
        return length
    }
}
