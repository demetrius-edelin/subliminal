import AppKit

/// One message that the app shows: a text or an image.
struct MessageItem: Codable, Identifiable, Equatable {
    enum Kind: String, Codable {
        case text
        case image
    }

    var id = UUID()
    var kind: Kind
    /// The text to show. The app uses this value only for a text message.
    var text: String = ""
    /// The file name of the image copy in the images folder.
    var imageFile: String = ""
    /// The original file name of the image. The settings window shows this name.
    var imageName: String = ""
    var enabled: Bool = true
}

/// A color in the sRGB color space.
struct RGBA: Codable, Equatable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double

    init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    init(_ color: NSColor) {
        let srgb = color.usingColorSpace(.sRGB) ?? NSColor.white
        red = Double(srgb.redComponent)
        green = Double(srgb.greenComponent)
        blue = Double(srgb.blueComponent)
        alpha = Double(srgb.alphaComponent)
    }

    var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }
}

enum Order: String, Codable, CaseIterable, Identifiable {
    case random
    case shuffle
    case sequential

    var id: String { rawValue }

    var label: String {
        switch self {
        case .random: "Random"
        case .shuffle: "Shuffle"
        case .sequential: "In sequence"
        }
    }
}

enum Placement: String, Codable, CaseIterable, Identifiable {
    case random
    case center

    var id: String { rawValue }

    var label: String {
        switch self {
        case .random: "Random position"
        case .center: "Center"
        }
    }
}

enum ScreenMode: String, Codable, CaseIterable, Identifiable {
    case all
    case primary
    case focused
    case random

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: "All screens"
        case .primary: "Primary screen"
        case .focused: "Screen with the active window"
        case .random: "One random screen"
        }
    }
}

/// All the user settings. The app keeps them in a JSON file.
struct Settings: Codable, Equatable {
    var items: [MessageItem] = [
        MessageItem(kind: .text, text: "I am calm"),
        MessageItem(kind: .text, text: "I am focused"),
    ]
    /// The time that each message stays on the screen, in display frames.
    var durationFrames = 2
    /// The shortest time between two messages, in seconds.
    var intervalMin = 3.0
    /// The longest time between two messages, in seconds.
    var intervalMax = 10.0
    var order = Order.random
    var placement = Placement.random
    var screenMode = ScreenMode.all
    var fontFamily = "Helvetica Neue"
    var fontSize = 48.0
    var bold = true
    var textColor = RGBA(red: 1, green: 1, blue: 1)
    var randomColor = false
    var outline = true
    /// If true, the app changes the size of each message to a random value from 50% to 150%.
    var randomSize = false
    /// The length of the longest side of an image, in points.
    var imageSize = 400.0
    var opacity = 1.0
    /// If true, the app does not show messages while the front app is in full-screen mode.
    var pauseForFullScreen = true
    /// If true, the app does not show messages while an app uses a camera.
    var pauseForCamera = true
    /// If true, the app does not show messages while an app uses a microphone.
    var pauseForMicrophone = true
    /// If true, the app starts the messages when it opens.
    var startOnLaunch = false
}

// The custom decoder is in an extension. Thus Swift keeps the default initializer.
// The decoder uses the default value for each key that the file does not have.
// Thus an old settings file stays valid after a new setting is added.
extension Settings {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Settings()

        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? container.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }

        items = value(.items, defaults.items)
        durationFrames = value(.durationFrames, defaults.durationFrames)
        intervalMin = value(.intervalMin, defaults.intervalMin)
        intervalMax = value(.intervalMax, defaults.intervalMax)
        order = value(.order, defaults.order)
        placement = value(.placement, defaults.placement)
        screenMode = value(.screenMode, defaults.screenMode)
        fontFamily = value(.fontFamily, defaults.fontFamily)
        fontSize = value(.fontSize, defaults.fontSize)
        bold = value(.bold, defaults.bold)
        textColor = value(.textColor, defaults.textColor)
        randomColor = value(.randomColor, defaults.randomColor)
        outline = value(.outline, defaults.outline)
        randomSize = value(.randomSize, defaults.randomSize)
        imageSize = value(.imageSize, defaults.imageSize)
        opacity = value(.opacity, defaults.opacity)
        pauseForFullScreen = value(.pauseForFullScreen, defaults.pauseForFullScreen)
        pauseForCamera = value(.pauseForCamera, defaults.pauseForCamera)
        pauseForMicrophone = value(.pauseForMicrophone, defaults.pauseForMicrophone)
        startOnLaunch = value(.startOnLaunch, defaults.startOnLaunch)
    }
}

/// Reads and writes the settings file and the image copies.
/// The files are in ~/Library/Application Support/Subliminal.
enum Storage {
    static let folder: URL = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Subliminal", isDirectory: true)
    static let imagesFolder = folder.appendingPathComponent("Images", isDirectory: true)
    static let settingsFile = folder.appendingPathComponent("settings.json")

    static var settingsFileExists: Bool {
        FileManager.default.fileExists(atPath: settingsFile.path)
    }

    static func load() -> Settings {
        guard let data = try? Data(contentsOf: settingsFile),
              let settings = try? JSONDecoder().decode(Settings.self, from: data)
        else { return Settings() }
        return settings
    }

    static func save(_ settings: Settings) {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(settings).write(to: settingsFile, options: .atomic)
        } catch {
            NSLog("Subliminal: cannot save the settings: \(error)")
        }
    }

    static func imageURL(_ name: String) -> URL {
        imagesFolder.appendingPathComponent(name)
    }

    /// Copies an image into the images folder and returns the name of the copy.
    /// The copy lets the app show the image after the user moves or deletes the original file.
    static func importImage(from source: URL) throws -> String {
        guard NSImage(contentsOf: source) != nil else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try FileManager.default.createDirectory(at: imagesFolder, withIntermediateDirectories: true)
        let ext = source.pathExtension.isEmpty ? "img" : source.pathExtension.lowercased()
        let name = UUID().uuidString + "." + ext
        try FileManager.default.copyItem(at: source, to: imageURL(name))
        return name
    }

    static func deleteImage(named name: String) {
        try? FileManager.default.removeItem(at: imageURL(name))
    }

    /// Reads a text file. The function tries UTF-8 first.
    /// Then it tries the encoding mark in the file (for example UTF-16). Then it tries Windows Latin 1.
    static func readText(from url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        if let text = String(data: data, encoding: .utf8) { return text }
        var encoding = String.Encoding.utf8
        if let text = try? String(contentsOf: url, usedEncoding: &encoding) { return text }
        if let text = String(data: data, encoding: .windowsCP1252) { return text }
        throw CocoaError(.fileReadInapplicableStringEncoding)
    }

    /// Returns one message for each line of the text.
    /// The function ignores empty lines and lines that start with "#".
    static func messageLines(in text: String) -> [String] {
        text.replacingOccurrences(of: "\u{FEFF}", with: "")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }
}
