import Foundation
import ServiceManagement
import UniformTypeIdentifiers

/// The shared state of the app. The settings window and the flash controller use it.
@MainActor
final class AppModel: ObservableObject {
    @Published var settings: Settings {
        didSet {
            if settings != oldValue { Storage.save(settings) }
        }
    }

    @Published var running = false
    /// The reason for the automatic pause, for example "camera in use". The value is nil if there is no pause.
    @Published var pauseReason: String?
    /// The refresh rate of the primary display, in frames per second.
    @Published var refreshRate = 60
    /// The name and the refresh rate of each screen, for example "Built-in Display: 120 Hz".
    @Published var screenRates: [String] = []
    /// The measured time on screen of the last message, in milliseconds.
    @Published var lastFlashMs: Double?
    /// The number of flashes that the system showed since the last start. One flash on two screens counts as two.
    @Published var shownFlashes = 0
    /// The number of flashes that the system did not show since the last start.
    @Published var droppedFlashes = 0
    /// A short message for the user, for example an error.
    @Published var status = ""
    /// True if macOS starts the app at login.
    @Published private(set) var startAtLogin = false

    init() {
        settings = Storage.load()
        refreshLoginItem()
    }

    /// The time of one display frame, in milliseconds.
    var frameMs: Double {
        1000 / Double(max(refreshRate, 1))
    }

    func record(_ result: FlashResult) {
        switch result {
        case .shown(let ms):
            shownFlashes += 1
            if let ms { lastFlashMs = ms }
        case .dropped:
            droppedFlashes += 1
        }
    }

    // MARK: - Messages

    func addText() {
        settings.items.append(MessageItem(kind: .text))
    }

    /// Adds files of different types. An image becomes an image message.
    /// A text file gives one text message for each line.
    func importFiles(_ urls: [URL]) {
        var images: [URL] = []
        var texts: [URL] = []
        for url in urls {
            let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
                ?? UTType(filenameExtension: url.pathExtension)
            if type?.conforms(to: .plainText) == true {
                texts.append(url)
            } else {
                images.append(url)
            }
        }
        if !images.isEmpty { addImages(images) }
        for url in texts { importTextFile(url) }
    }

    func addImages(_ urls: [URL]) {
        var failed = 0
        for url in urls {
            do {
                let file = try Storage.importImage(from: url)
                settings.items.append(MessageItem(kind: .image, imageFile: file, imageName: url.lastPathComponent))
            } catch {
                failed += 1
            }
        }
        status = failed > 0 ? "Cannot add \(failed) file(s). Use an image file." : ""
    }

    /// Adds one text message for each line of the file. The function skips messages that are already in the list.
    func importTextFile(_ url: URL) {
        let text: String
        do {
            text = try Storage.readText(from: url)
        } catch {
            status = "Cannot read \(url.lastPathComponent)."
            return
        }

        var known = Set(settings.items.filter { $0.kind == .text }.map(\.text))
        var added = 0
        var skipped = 0
        for line in Storage.messageLines(in: text) {
            if known.contains(line) {
                skipped += 1
                continue
            }
            known.insert(line)
            settings.items.append(MessageItem(kind: .text, text: line))
            added += 1
        }

        var parts = ["Added \(added) message(s) from \(url.lastPathComponent)."]
        if skipped > 0 { parts.append("Skipped \(skipped) duplicate(s).") }
        status = parts.joined(separator: " ")
    }

    /// Replaces the image of an image message. The message keeps its position in the list and its on/off setting.
    func replaceImage(id: UUID, with url: URL) {
        guard let index = settings.items.firstIndex(where: { $0.id == id }),
              settings.items[index].kind == .image
        else { return }
        do {
            let file = try Storage.importImage(from: url)
            let oldFile = settings.items[index].imageFile
            settings.items[index].imageFile = file
            settings.items[index].imageName = url.lastPathComponent
            Storage.deleteImage(named: oldFile)
            Renderer.forget(oldFile)
            status = ""
        } catch {
            status = "Cannot use \(url.lastPathComponent). Use an image file."
        }
    }

    func removeItem(id: UUID) {
        guard let index = settings.items.firstIndex(where: { $0.id == id }) else { return }
        let item = settings.items.remove(at: index)
        if item.kind == .image {
            Storage.deleteImage(named: item.imageFile)
            Renderer.forget(item.imageFile)
        }
    }

    // MARK: - Login item

    /// Reads the login item state from macOS. The user can change it in System Settings.
    func refreshLoginItem() {
        startAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setStartAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
            status = ""
        } catch {
            status = "Cannot change the login item: \(error.localizedDescription)"
        }
        if service.status == .requiresApproval {
            status = "Allow Subliminal in System Settings > General > Login Items."
            SMAppService.openSystemSettingsLoginItems()
        }
        refreshLoginItem()
    }
}
