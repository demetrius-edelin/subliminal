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

        add(to: menu, "Settings…", #selector(showSettings), key: ",")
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

    @objc func showSettings() {
        if settingsWindow == nil {
            let hosting = NSHostingController(rootView: SettingsView(model: model, controller: controller))
            let window = NSWindow(contentViewController: hosting)
            window.title = "Subliminal"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 580, height: 760))
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        // The user can change the login item in System Settings. Read the current state.
        model.refreshLoginItem()
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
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
