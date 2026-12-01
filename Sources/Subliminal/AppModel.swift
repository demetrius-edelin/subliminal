import Foundation

/// The shared state of the app. The settings window and the flash controller use it.
@MainActor
final class AppModel: ObservableObject {
    @Published var settings: Settings {
        didSet {
            if settings != oldValue { Storage.save(settings) }
        }
    }

    @Published var running = false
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

    init() {
        settings = Storage.load()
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

    func addText() {
        settings.items.append(MessageItem(kind: .text))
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

    func removeItem(id: UUID) {
        guard let index = settings.items.firstIndex(where: { $0.id == id }) else { return }
        let item = settings.items.remove(at: index)
        if item.kind == .image {
            Storage.deleteImage(named: item.imageFile)
            Renderer.forget(item.imageFile)
        }
    }
}
