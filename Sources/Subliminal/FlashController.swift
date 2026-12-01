import AppKit

/// Selects the messages, sets the time of each flash, and sends each message to the overlay windows.
@MainActor
final class FlashController {
    private let model: AppModel
    private var windows: [OverlayWindow] = []
    private var timer: Timer?
    private var nextIndex = 0
    private var screenObserver: NSObjectProtocol?

    init(model: AppModel) {
        self.model = model
        rebuildWindows()
        // Make the windows again when the user connects a screen, removes a screen, or changes the resolution.
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuildWindows() }
        }
    }

    func rebuildWindows() {
        windows.forEach { $0.teardown() }
        windows = NSScreen.screens.map { screen in
            let window = OverlayWindow(screen: screen)
            window.onFinish = { [weak self] result in
                self?.model.record(result)
            }
            return window
        }
        model.refreshRate = NSScreen.screens.first?.maximumFramesPerSecond ?? 60
        model.screenRates = NSScreen.screens.map { "\($0.localizedName): \($0.maximumFramesPerSecond) Hz" }
    }

    func start() {
        guard !model.running else { return }
        guard !usableItems(model.settings).isEmpty else {
            model.status = "Add a message first."
            return
        }
        model.status = ""
        model.shownFlashes = 0
        model.droppedFlashes = 0
        model.running = true
        scheduleNext()
    }

    func stop() {
        model.running = false
        timer?.invalidate()
        timer = nil
    }

    func toggle() {
        model.running ? stop() : start()
    }

    /// Shows one message on the screens from the settings.
    func flash(frames: Int) {
        let settings = model.settings
        guard let item = nextItem(settings) else {
            model.status = "Add a message first."
            return
        }
        model.status = ""

        let targets: [OverlayWindow]
        switch settings.screenMode {
        case .all: targets = windows
        case .primary: targets = Array(windows.prefix(1))
        case .focused: targets = overlayForActiveScreen().map { [$0] } ?? []
        case .random: targets = windows.randomElement().map { [$0] } ?? []
        }

        for window in targets {
            let screen = window.targetScreen
            let scale = screen.backingScaleFactor
            // Keep the message out of the camera notch and the rounded corners.
            let insets = screen.safeAreaInsets
            let area = CGRect(
                x: insets.left,
                y: insets.bottom,
                width: screen.frame.width - insets.left - insets.right,
                height: screen.frame.height - insets.top - insets.bottom
            )
            let maxSize = CGSize(width: area.width * 0.9, height: area.height * 0.9)
            guard let rendered = Renderer.render(item, settings: settings, scale: scale, maxSize: maxSize) else {
                continue
            }

            let origin: CGPoint
            switch settings.placement {
            case .random:
                origin = CGPoint(
                    x: area.minX + .random(in: 0...max(0, area.width - rendered.size.width)),
                    y: area.minY + .random(in: 0...max(0, area.height - rendered.size.height))
                )
            case .center:
                origin = CGPoint(
                    x: area.midX - rendered.size.width / 2,
                    y: area.midY - rendered.size.height / 2
                )
            }
            // Put the message on a full pixel. This keeps the text sharp.
            let snapped = CGPoint(x: (origin.x * scale).rounded() / scale, y: (origin.y * scale).rounded() / scale)
            window.show(rendered.bitmap, origin: snapped, frames: frames)
        }
    }

    /// Returns the overlay window on the screen with the active window.
    /// If the front app has no window, it returns the overlay window on the screen with the mouse pointer.
    private func overlayForActiveScreen() -> OverlayWindow? {
        if let frame = activeWindowFrame(),
           let best = windows.max(by: { overlap($0.targetScreen.frame, frame) < overlap($1.targetScreen.frame, frame) }),
           overlap(best.targetScreen.frame, frame) > 0 {
            return best
        }
        let mouse = NSEvent.mouseLocation
        return windows.first { NSMouseInRect(mouse, $0.targetScreen.frame, false) } ?? windows.first
    }

    /// Returns the frame of the front window of the active app, in AppKit screen coordinates.
    /// The system window list gives the window frames without a special permission.
    private func activeWindowFrame() -> CGRect? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let primaryHeight = NSScreen.screens.first?.frame.height,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else { return nil }

        // The list starts with the front window. Layer 0 contains the normal app windows.
        for info in list {
            guard (info[kCGWindowOwnerPID as String] as? Int).map(pid_t.init) == pid,
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let boundsInfo = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsInfo),
                  bounds.width > 50, bounds.height > 50
            else { continue }
            // The window list uses a top-left origin. AppKit uses a bottom-left origin.
            return CGRect(x: bounds.minX, y: primaryHeight - bounds.maxY, width: bounds.width, height: bounds.height)
        }
        return nil
    }

    private func overlap(_ first: CGRect, _ second: CGRect) -> CGFloat {
        let shared = first.intersection(second)
        return shared.isNull ? 0 : shared.width * shared.height
    }

    private func scheduleNext() {
        timer?.invalidate()
        guard model.running else { return }

        let settings = model.settings
        let low = max(0.1, min(settings.intervalMin, settings.intervalMax))
        let high = max(low, settings.intervalMin, settings.intervalMax)
        let delay = Double.random(in: low...high)

        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.model.running else { return }
                self.flash(frames: self.model.settings.durationFrames)
                self.scheduleNext()
            }
        }
        // The common mode lets the timer fire while the menu bar menu is open.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func nextItem(_ settings: Settings) -> MessageItem? {
        let items = usableItems(settings)
        guard !items.isEmpty else { return nil }
        switch settings.order {
        case .random:
            return items.randomElement()
        case .sequential:
            let item = items[nextIndex % items.count]
            nextIndex = (nextIndex + 1) % items.count
            return item
        }
    }

    private func usableItems(_ settings: Settings) -> [MessageItem] {
        settings.items.filter { item in
            guard item.enabled else { return false }
            switch item.kind {
            case .text: return !item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            case .image: return !item.imageFile.isEmpty
            }
        }
    }
}
