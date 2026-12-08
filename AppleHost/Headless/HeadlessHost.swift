#if os(macOS)
import AppKit
import GamePersistence
import ImageIO
import Metal
import MetalKit
import SwiftUI
import UniformTypeIdentifiers

/// Runs the real game with no window on screen: the real `HostView` in an
/// `NSWindow` that is never ordered in, drawn by the real `MetalRenderer` into
/// an offscreen texture on a 60 Hz main-queue timer, with input delivered as
/// synthesized `NSEvent`s to the view's existing handlers and key monitor.
///
/// The app runs with activation policy `.prohibited` (no Dock icon, never
/// active), on an isolated model: in-memory settings and audio settings, no
/// audio output, and saves under `<out>/saves`.
@MainActor
final class HeadlessHost {
    /// The SwiftUI WindowGroup window's style: full-size content under a
    /// title bar, so the view's safe area matches the windowed game's.
    static let windowStyle: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
    static let framesPerSecond = 60.0

    let options: HeadlessOptions
    let audioEngine: AudioEngine
    let model: GameModel
    let window: NSWindow
    /// Called by the in-game Quit after `shutdown()`; nil exits the process
    /// with status 0. Never terminates any other process.
    var onQuit: (() -> Void)?
    /// Called after every drawn frame (recording).
    var onFrame: (() -> Void)?

    /// The current Metal view and its renderer; replaced whenever SwiftUI
    /// rebuilds the surface (`GameModel.renderGeneration`).
    var view: InputMetalView { surface().view }
    var renderer: MetalRenderer { surface().renderer }
    /// Frames drawn since launch (by the timer or by `step`).
    private(set) var frameCount = 0
    /// Last pointer position given to an input helper, in capture pixels
    /// (origin top-left); nil before the first mouse event.
    private(set) var pointer: CGPoint?

    private let device: MTLDevice
    private var currentSurface: (view: InputMetalView, renderer: MetalRenderer)?
    /// The persistent offscreen frame, recreated only when the size changes.
    private var frameTexture: MTLTexture?
    /// The texture and command buffer of the last committed frame.
    private var lastFrame: (texture: MTLTexture, commandBuffer: MTLCommandBuffer)?
    private var frameTimer: Timer?
    private var frameWaiters: [(target: Int, continuation: CheckedContinuation<Void, Never>)] = []
    private var activity: NSObjectProtocol?

    init(options: HeadlessOptions) throws {
        // A window server session is required for NSWindow/NSHostingView.
        guard CGSessionCopyCurrentDictionary() != nil else { throw HeadlessError.noGUISession }
        guard let device = MTLCreateSystemDefaultDevice() else { throw HeadlessError.noMetalDevice }
        self.device = device
        self.options = options

        // Isolation first: the save folder is resolved on the first SaveStore
        // use, which happens inside GameModel.init. Always overwritten, so an
        // inherited NOIRPX_SAVE_DIR never points a headless run at real saves.
        do {
            try FileManager.default.createDirectory(at: options.saveDirectory, withIntermediateDirectories: true)
        } catch {
            throw HeadlessError.io("cannot create \(options.saveDirectory.path): \(error.localizedDescription)")
        }
        setenv(SaveStore.directoryEnvironmentKey, options.saveDirectory.path, 1)

        audioEngine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                                  engineStartMode: .disabled)
        let settings = InMemorySettingsStorage()
        settings.set(options.streamedRun, forKey: SettingsStore.streamedRunKey)
        model = GameModel(settingsStorage: settings, audioEngine: audioEngine)

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: options.width, height: options.height),
                          styleMask: Self.windowStyle, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = InstanceLabel.currentWindowTitle()

        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled],
            reason: "Noirpx headless capture"
        )

        model.quitHandler = { [weak self] in self?.quit() }
        let hostingView = NSHostingView(rootView: HostView(model: self.model) { [weak self] view, renderer in
            self?.adopt(view: view, renderer: renderer)
        })
        hostingView.sizingOptions = []
        window.contentView = hostingView
        hostingView.layoutSubtreeIfNeeded()
        // SwiftUI may build the representable on a later run-loop pass.
        let deadline = Date(timeIntervalSinceNow: 5)
        while currentSurface == nil, Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01))
            hostingView.layoutSubtreeIfNeeded()
        }
        guard currentSurface != nil else { throw HeadlessError.surfaceNotReady }
        model.resetClock()
    }

    // MARK: - Frames

    /// Starts the 60 Hz frame timer (idempotent).
    func start() {
        guard frameTimer == nil else { return }
        let timer = Timer(timeInterval: 1 / Self.framesPerSecond, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.drawFrame() }
        }
        RunLoop.main.add(timer, forMode: .common)
        frameTimer = timer
    }

    /// Stops the frame timer; the last frame stays readable.
    func stop() {
        frameTimer?.invalidate()
        frameTimer = nil
    }

    var isRunning: Bool { frameTimer != nil }

    /// Advances `frames` frames at the live frame rate: waits for the timer's
    /// frames while it runs, otherwise draws them itself.
    func step(frames: Int) async {
        guard frames > 0 else { return }
        let target = frameCount + frames
        if isRunning {
            await withCheckedContinuation { continuation in
                frameWaiters.append((target: target, continuation: continuation))
            }
            return
        }
        while frameCount < target {
            drawFrame()
            if frameCount < target {
                try? await Task.sleep(nanoseconds: UInt64(1_000_000_000 / Self.framesPerSecond))
            }
        }
    }

    /// The last committed frame as an image, after the GPU finished it. A menu
    /// frame skipped as unchanged leaves the previous one in place, so this is
    /// always what the window would be showing.
    func snapshot() async throws -> CGImage {
        try Self.image(of: completedFrame())
    }

    /// The last committed frame's texture, after the GPU finished it. The next
    /// drawn frame overwrites it.
    func completedFrame() throws -> MTLTexture {
        guard let (texture, commandBuffer) = lastFrame else { throw HeadlessError.noFrame }
        try Self.finishGPUWork(of: commandBuffer)
        return texture
    }

    /// Blocks until the frame's command buffer completed (a frame is a few
    /// milliseconds of GPU work) and surfaces its error.
    private static func finishGPUWork(of commandBuffer: MTLCommandBuffer) throws {
        commandBuffer.waitUntilCompleted()
        if let error = commandBuffer.error { throw HeadlessError.frameFailed(error.localizedDescription) }
    }

    /// Changes the window's content size (points); the next frame uses it.
    func resize(width: Int, height: Int) {
        window.setContentSize(NSSize(width: width, height: height))
        window.contentView?.layoutSubtreeIfNeeded()
        configureDrawableSize(of: view)
    }

    /// Stops drawing and releases the activity assertion. The simulation
    /// worker's thread ends with the process.
    func shutdown() {
        stop()
        for waiter in frameWaiters { waiter.continuation.resume() }
        frameWaiters.removeAll()
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    private func drawFrame() {
        // Let SwiftUI apply pending model changes to the representable (and
        // rebuild it after a renderGeneration change) before drawing.
        window.contentView?.layoutSubtreeIfNeeded()
        view.draw()
        frameCount += 1
        onFrame?()
        let ready = frameWaiters.filter { $0.target <= frameCount }
        frameWaiters.removeAll { $0.target <= frameCount }
        for waiter in ready { waiter.continuation.resume() }
    }

    private func quit() {
        shutdown()
        if let onQuit {
            onQuit()
        } else {
            exit(0)
        }
    }

    // MARK: - Surface

    private func surface() -> (view: InputMetalView, renderer: MetalRenderer) {
        guard let currentSurface else { preconditionFailure("HeadlessHost.init guarantees a surface") }
        return currentSurface
    }

    /// Takes over a new view/renderer pair: no display link, a fixed drawable
    /// size, and frames drawn into the host's offscreen texture.
    private func adopt(view: InputMetalView, renderer: MetalRenderer) {
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.autoResizeDrawable = false
        configureDrawableSize(of: view)
        renderer.frameTargetProvider = { [weak self] view in self?.offscreenTarget(for: view) }
        currentSurface = (view, renderer)
    }

    private func configureDrawableSize(of view: MTKView) {
        let size = window.contentRect(forFrameRect: window.frame).size
        let scale = CGFloat(options.scale)
        view.drawableSize = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
    }

    private func offscreenTarget(for view: MTKView) -> FrameTarget? {
        let width = Int(view.drawableSize.width)
        let height = Int(view.drawableSize.height)
        guard width > 0, height > 0 else { return nil }
        if let texture = frameTexture, texture.width == width, texture.height == height {
            // Reuse.
        } else {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false
            )
            descriptor.usage = [.renderTarget, .shaderRead]
            descriptor.storageMode = device.hasUnifiedMemory ? .shared : .managed
            guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
            frameTexture = texture
        }
        guard let texture = frameTexture else { return nil }
        return FrameTarget(texture: texture, finish: { [weak self] commandBuffer in
            if texture.storageMode == .managed, let blit = commandBuffer.makeBlitCommandEncoder() {
                blit.synchronize(resource: texture)
                blit.endEncoding()
            }
            MainActor.assumeIsolated { self?.lastFrame = (texture, commandBuffer) }
        })
    }

    // MARK: - Input (capture pixels, origin top-left)

    enum MouseButton { case left, right }

    func mouseMove(x: Double, y: Double) {
        send(mouse: .mouseMoved, x: x, y: y, clickCount: 0)
    }

    func mouseDown(_ button: MouseButton = .left, x: Double, y: Double) {
        send(mouse: button == .left ? .leftMouseDown : .rightMouseDown, x: x, y: y, clickCount: 1)
    }

    func mouseDrag(_ button: MouseButton = .left, x: Double, y: Double) {
        send(mouse: button == .left ? .leftMouseDragged : .rightMouseDragged, x: x, y: y, clickCount: 1)
    }

    func mouseUp(_ button: MouseButton = .left, x: Double, y: Double) {
        send(mouse: button == .left ? .leftMouseUp : .rightMouseUp, x: x, y: y, clickCount: 1)
    }

    /// Delivers a key press through the app's event dispatch, where the view's
    /// key monitor handles it exactly as a typed key. `keyCode` is the virtual
    /// key code (US layout), `characters` what the key types.
    func keyDown(keyCode: UInt16, characters: String, modifiers: NSEvent.ModifierFlags = [], isARepeat: Bool = false) {
        send(key: .keyDown, keyCode: keyCode, characters: characters, modifiers: modifiers, isARepeat: isARepeat)
    }

    func keyUp(keyCode: UInt16, characters: String, modifiers: NSEvent.ModifierFlags = []) {
        send(key: .keyUp, keyCode: keyCode, characters: characters, modifiers: modifiers, isARepeat: false)
    }

    /// Capture pixels (origin top-left) to the view's window coordinates.
    private func windowLocation(x: Double, y: Double) -> NSPoint {
        let view = self.view
        let scale = Double(options.scale)
        let pointX = x / scale
        let pointY = y / scale
        let local = NSPoint(x: view.bounds.minX + pointX,
                            y: view.isFlipped ? view.bounds.minY + pointY : view.bounds.maxY - pointY)
        return view.convert(local, to: nil)
    }

    private func send(mouse type: NSEvent.EventType, x: Double, y: Double, clickCount: Int) {
        pointer = CGPoint(x: x, y: y)
        guard let event = NSEvent.mouseEvent(
            with: type, location: windowLocation(x: x, y: y), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: clickCount, pressure: type == .mouseMoved ? 0 : 1
        ) else { return }
        // Straight to the view's overrides: the window is never key or
        // visible, so AppKit's own mouse routing (which would try to activate
        // and order it front) is bypassed.
        let view = self.view
        switch type {
        case .mouseMoved: view.mouseMoved(with: event)
        case .leftMouseDown: view.mouseDown(with: event)
        case .leftMouseDragged: view.mouseDragged(with: event)
        case .leftMouseUp: view.mouseUp(with: event)
        case .rightMouseDown: view.rightMouseDown(with: event)
        case .rightMouseDragged: view.rightMouseDragged(with: event)
        case .rightMouseUp: view.rightMouseUp(with: event)
        default: preconditionFailure("not a mouse event type: \(type)")
        }
    }

    private func send(key type: NSEvent.EventType, keyCode: UInt16, characters: String,
                      modifiers: NSEvent.ModifierFlags, isARepeat: Bool) {
        guard let event = NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: isARepeat, keyCode: keyCode
        ) else { return }
        NSApp.sendEvent(event)
    }

    // MARK: - Images

    /// Reads a `.bgra8Unorm` CPU-visible texture into an sRGB image.
    static func image(of texture: MTLTexture) throws -> CGImage {
        let width = texture.width, height = texture.height
        let bytesPerRow = width * 4
        var bytes = [UInt8](repeating: 0, count: bytesPerRow * height)
        bytes.withUnsafeMutableBytes { buffer in
            texture.getBytes(buffer.baseAddress!, bytesPerRow: bytesPerRow,
                             from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: bytesPerRow, space: space, bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
                                  provider: provider, decode: nil, shouldInterpolate: false,
                                  intent: .defaultIntent) else {
            throw HeadlessError.io("cannot build an image from the frame")
        }
        return image
    }

    static func writePNG(_ image: CGImage, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw HeadlessError.io("cannot create \(url.path)")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw HeadlessError.io("cannot write \(url.path)") }
    }
}
#endif
