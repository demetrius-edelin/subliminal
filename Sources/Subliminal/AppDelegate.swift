import AppKit
import Combine
import SwiftUI

/// Sets up the menu bar item, the overlay windows, and the settings window.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = AppModel()
    private var controller: FlashController!
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let firstLaunch = !Storage.settingsFileExists

        // The app has a menu bar item but no Dock icon.
        NSApp.setActivationPolicy(.accessory)
        // The main menu is not visible. It gives the keyboard shortcuts for copy, paste, and close.
        NSApp.mainMenu = makeMainMenu()

        controller = FlashController(model: model)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        model.$running
            .sink { [weak self] running in
                MainActor.assumeIsolated { self?.updateIcon(running: running) }
            }
            .store(in: &cancellables)

        if firstLaunch {
            Storage.save(model.settings)
            showSettings()
        }
        if model.settings.startOnLaunch {
            controller.start()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // MARK: - Menu bar

    private func updateIcon(running: Bool) {
        let name = running ? "eye.fill" : "eye.slash"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Subliminal")
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.toolTip = running ? "Subliminal: running" : "Subliminal: stopped"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        add(to: menu, model.running ? "Stop" : "Start", #selector(toggleRunning))
        if model.running, let reason = model.pauseReason {
            let paused = NSMenuItem(title: "Paused: \(reason)", action: nil, keyEquivalent: "")
            paused.isEnabled = false
            menu.addItem(paused)
        }
        menu.addItem(.separator())
        add(to: menu, "Test Flash", #selector(testFlash))
        add(to: menu, "Slow Preview (1 Second)", #selector(slowPreview))
        menu.addItem(.separator())

        let info = NSMenuItem(
            title: String(format: "%d Hz · 1 frame = %.1f ms", model.refreshRate, model.frameMs),
            action: nil,
            keyEquivalent: ""
        )
        info.isEnabled = false
        menu.addItem(info)
        menu.addItem(.separator())

        add(to: menu, "Settings…", #selector(openSettingsFromMenu), key: ",")
        let quit = NSMenuItem(title: "Quit Subliminal", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    private func add(to menu: NSMenu, _ title: String, _ action: Selector, key: String = "") {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
    }

    @objc private func toggleRunning() {
        controller.toggle()
    }

    @objc private func testFlash() {
        controller.flash(frames: model.settings.durationFrames)
    }

    @objc private func slowPreview() {
        controller.flash(frames: model.refreshRate)
    }

    // MARK: - Settings window

    /// Opens the settings window when the user opens the app again, for example from Finder or Spotlight.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    @objc private func openSettingsFromMenu() {
        // Use the screen of the menu bar that the user clicked.
        let screen = statusItem.button?.window?.screen
        // The menu is still closing at this time. When the menu closes, macOS can give the focus
        // back to the previous app, and that app then covers the window. Thus wait until the menu is closed.
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.showSettings(on: screen) }
        }
    }

    /// Shows the settings window in front of all other windows.
    /// If the window is on a different screen, the app moves it to the center of `screen`.
    /// If `screen` is nil, the app uses the screen with the mouse pointer.
    func showSettings(on screen: NSScreen? = nil) {
        let window = settingsWindow ?? makeSettingsWindow()
        settingsWindow = window

        // The user can change the login item in System Settings. Read the current state.
        model.refreshLoginItem()

        let mouse = NSEvent.mouseLocation
        if let target = screen ?? NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }),
           mostOverlappedScreen(for: window.frame) != target {
            center(window, on: target)
        }

        // Show the window first. This works also if macOS does not let the app become active.
        window.orderFrontRegardless()
        window.makeKey()
        NSApp.activate()
    }

    private func makeSettingsWindow() -> NSWindow {
        let hosting = NSHostingController(rootView: SettingsView(model: model, controller: controller))
        let window = NSWindow(contentViewController: hosting)
        window.title = "Subliminal"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 580, height: 760))
        window.isReleasedWhenClosed = false
        // Show the window on the current Space, also over an app in full-screen mode.
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.center()
        return window
    }

    private func mostOverlappedScreen(for frame: CGRect) -> NSScreen? {
        NSScreen.screens.max { first, second in
            let a = first.frame.intersection(frame)
            let b = second.frame.intersection(frame)
            return (a.isNull ? 0 : a.width * a.height) < (b.isNull ? 0 : b.width * b.height)
        }
    }

    private func center(_ window: NSWindow, on screen: NSScreen) {
        let area = screen.visibleFrame
        var frame = window.frame
        frame.size.width = min(frame.width, area.width)
        frame.size.height = min(frame.height, area.height)
        frame.origin = CGPoint(x: area.midX - frame.width / 2, y: area.midY - frame.height / 2)
        window.setFrame(frame, display: false)
    }

    private func makeMainMenu() -> NSMenu {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Subliminal", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)

        return mainMenu
    }
}
