import AppKit
import Metal
import QuartzCore

/// The result of one flash.
enum FlashResult {
    /// The message was on the screen. The value is the measured time on screen in milliseconds, if the system gave it.
    case shown(Double?)
    /// The system did not show the message.
    case dropped
}

/// A transparent window that covers one screen.
/// The window is above all other windows, and mouse clicks go through it.
///
/// The window draws with Metal. It sends one frame for each display refresh during a flash.
/// Each frame has an exact display time on the clock of the display.
/// Thus the main thread timing has no effect on the time on screen.
/// The system also tells the window when each frame came on the screen.
/// The window uses these times to measure the real time on screen.
final class OverlayWindow: NSPanel {
    private static let device = MTLCreateSystemDefaultDevice()
    private static let commandQueue = device?.makeCommandQueue()

    /// The number of frames to wait before the message comes on.
    /// A ProMotion display can use a low refresh rate when the screen does not change.
    /// This wait lets the display go back to its full rate.
    private static let warmUpFrames = 6
    /// On this warm-up frame, the window sends one clear frame.
    /// The system can drop the first frame after a size change. The clear frame takes that place.
    private static let primeFrame = 3
    /// The maximum number of frames to wait for the results from the system.
    private static let resultTimeoutFrames = 60

    private enum Phase {
        case idle
        case warmUp(remaining: Int)
        case presenting(step: Int)
        case waiting(remaining: Int)
    }

    /// The type of result that the app needs from a frame.
    private enum Track {
        case none
        case content
        case end
    }

    let targetScreen: NSScreen
    /// The window calls this closure after each flash.
    var onFinish: ((FlashResult) -> Void)?

    private let metalLayer = CAMetalLayer()
    private var displayLink: CADisplayLink?
    private var phase = Phase.idle
    private var texture: MTLTexture?
    private var frames = 1
    private var firstRefresh: CFTimeInterval = 0
    private var frameDuration: CFTimeInterval = 0
    /// The number of the current flash. The window ignores late results from an earlier flash.
    private var flashID = 0
    private var openResults = 0
    private var shownAt: CFTimeInterval?
    private var hiddenAt: CFTimeInterval?

    var isBusy: Bool {
        if case .idle = phase { return false }
        return true
    }

    init(screen: NSScreen) {
        targetScreen = screen
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        // Ask macOS to keep this window out of screenshots and screen recordings.
        // Some capture methods do not obey this setting. Thus the app also has the automatic pause.
        sharingType = .none

        // The view hosts its own layer. Thus the app has full control of the layer tree.
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.layer = CALayer()
        view.wantsLayer = true

        metalLayer.device = Self.device
        metalLayer.pixelFormat = .bgra8Unorm
        // The window copies the message into the drawable. A copy needs this setting.
        metalLayer.framebufferOnly = false
        metalLayer.isOpaque = false
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metalLayer.contentsScale = screen.backingScaleFactor
        metalLayer.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
        metalLayer.drawableSize = CGSize(width: 1, height: 1)
        // Remove the default animations. A change must not animate.
        metalLayer.actions = [
            "bounds": NSNull(), "position": NSNull(), "frame": NSNull(),
            "hidden": NSNull(), "opacity": NSNull(), "contents": NSNull(),
        ]
        view.layer?.addSublayer(metalLayer)
        contentView = view
        setFrame(screen.frame, display: false)

        let link = view.displayLink(target: self, selector: #selector(step(_:)))
        let rate = Float(max(screen.maximumFramesPerSecond, 60))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        displayLink = link

        orderFrontRegardless()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Shows the bitmap at the origin (in window points) for the number of display frames.
    /// If the window shows a different message now, it ignores the request.
    func show(_ bitmap: Bitmap, origin: CGPoint, frames: Int) {
        guard !isBusy, let displayLink, let device = Self.device,
              let texture = makeTexture(bitmap, device: device)
        else { return }

        self.texture = texture
        self.frames = max(1, frames)
        flashID += 1
        openResults = 0
        shownAt = nil
        hiddenAt = nil

        // Move the layer while it is clear. The change is complete before the warm-up ends.
        let scale = targetScreen.backingScaleFactor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metalLayer.frame = CGRect(
            x: origin.x,
            y: origin.y,
            width: CGFloat(bitmap.width) / scale,
            height: CGFloat(bitmap.height) / scale
        )
        CATransaction.commit()
        metalLayer.drawableSize = CGSize(width: bitmap.width, height: bitmap.height)

        orderFrontRegardless()
        phase = .warmUp(remaining: Self.warmUpFrames)
        displayLink.isPaused = false
    }

    /// Stops the display link and closes the window.
    func teardown() {
        displayLink?.invalidate()
        displayLink = nil
        orderOut(nil)
        close()
    }

    // The display link calls this method one time for each display refresh.
    // During a flash, the window sends each frame two refreshes before its display time.
    // Frames 0 to N-1 contain the message. Frame N is clear.
    @objc private func step(_ link: CADisplayLink) {
        switch phase {
        case .idle:
            link.isPaused = true

        case .warmUp(let remaining):
            if remaining == Self.primeFrame {
                present(content: false, at: nil, track: .none)
            }
            if remaining > 0 {
                phase = .warmUp(remaining: remaining - 1)
                return
            }
            frameDuration = link.targetTimestamp - link.timestamp
            firstRefresh = link.targetTimestamp + frameDuration
            present(content: true, at: displayTime(step: 0), track: .content)
            if frames == 1 {
                present(content: false, at: displayTime(step: 1), track: .end)
                phase = .waiting(remaining: Self.resultTimeoutFrames)
            } else {
                phase = .presenting(step: 1)
            }

        case .presenting(let step):
            if step < frames {
                present(content: true, at: displayTime(step: step), track: .content)
                phase = .presenting(step: step + 1)
            } else {
                present(content: false, at: displayTime(step: step), track: .end)
                phase = .waiting(remaining: Self.resultTimeoutFrames)
            }

        case .waiting(let remaining):
            if openResults == 0 || remaining <= 0 {
                finish()
            } else {
                phase = .waiting(remaining: remaining - 1)
            }
        }
    }

    /// Returns the display time for a step of the flash.
    /// The time is a quarter frame before the target refresh. Metal shows the frame at the first refresh after this time.
    private func displayTime(step: Int) -> CFTimeInterval {
        firstRefresh + (Double(step) - 0.25) * frameDuration
    }

    /// Sends one frame to the display. The frame contains the message or is clear.
    /// If `time` is nil, the frame comes on at the next possible refresh.
    private func present(content: Bool, at time: CFTimeInterval?, track: Track) {
        guard let queue = Self.commandQueue,
              let drawable = metalLayer.nextDrawable(),
              let buffer = queue.makeCommandBuffer()
        else { return }

        let target = drawable.texture
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        buffer.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()

        if content, let texture, let blit = buffer.makeBlitCommandEncoder() {
            let size = MTLSize(
                width: min(texture.width, target.width),
                height: min(texture.height, target.height),
                depth: 1
            )
            blit.copy(
                from: texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: size,
                to: target, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin()
            )
            blit.endEncoding()
        }

        if track != .none {
            openResults += 1
            let id = flashID
            drawable.addPresentedHandler { [weak self] presented in
                // The value is 0 if the system did not show the frame.
                let time = presented.presentedTime
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.record(time, track: track, id: id) }
                }
            }
        }

        if let time {
            buffer.present(drawable, atTime: time)
        } else {
            buffer.present(drawable)
        }
        buffer.commit()
    }

    private func record(_ time: CFTimeInterval, track: Track, id: Int) {
        guard id == flashID else { return }
        openResults -= 1
        guard time > 0 else { return }
        switch track {
        case .content: shownAt = min(shownAt ?? time, time)
        case .end: hiddenAt = time
        case .none: break
        }
    }

    private func finish() {
        displayLink?.isPaused = true
        phase = .idle
        texture = nil

        let result: FlashResult
        if let shownAt {
            result = .shown(hiddenAt.map { ($0 - shownAt) * 1000 })
        } else {
            result = .dropped
        }
        onFinish?(result)
    }

    private func makeTexture(_ bitmap: Bitmap, device: MTLDevice) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: bitmap.width,
            height: bitmap.height,
            mipmapped: false
        )
        descriptor.usage = [.shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        bitmap.pixels.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake2D(0, 0, bitmap.width, bitmap.height),
                mipmapLevel: 0,
                withBytes: base,
                bytesPerRow: bitmap.bytesPerRow
            )
        }
        return texture
    }
}
