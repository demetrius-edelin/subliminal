import AppKit

/// The pixels of a message in BGRA format with premultiplied alpha. The first row is the top row.
/// Metal uses this format directly.
struct Bitmap {
    let pixels: Data
    let width: Int
    let height: Int
    let bytesPerRow: Int
}

/// A message that is ready to show: a bitmap and its size in points.
struct RenderedMessage {
    let bitmap: Bitmap
    let size: CGSize
}

/// Draws a text or an image into a bitmap.
/// The app draws each message before it starts the flash.
/// Thus the drawing time has no effect on the time on screen.
@MainActor
enum Renderer {
    private static var imageCache: [String: NSImage] = [:]

    static func render(_ item: MessageItem, settings: Settings, scale: CGFloat, maxSize: CGSize) -> RenderedMessage? {
        let factor: CGFloat = settings.randomSize ? .random(in: 0.5...1.5) : 1
        switch item.kind {
        case .text:
            return renderText(item.text, settings: settings, factor: factor, scale: scale, maxSize: maxSize)
        case .image:
            return renderImage(item.imageFile, settings: settings, factor: factor, scale: scale, maxSize: maxSize)
        }
    }

    /// Returns the font from the settings. If the font family does not exist, it returns the system font.
    static func font(settings: Settings, size: CGFloat) -> NSFont {
        let manager = NSFontManager.shared
        let traits: NSFontTraitMask = settings.bold ? .boldFontMask : []
        if let font = manager.font(withFamily: settings.fontFamily, traits: traits, weight: 5, size: size) {
            return font
        }
        if let font = manager.font(withFamily: settings.fontFamily, traits: [], weight: 5, size: size) {
            return font
        }
        return NSFont.systemFont(ofSize: size, weight: settings.bold ? .bold : .regular)
    }

    static func image(named name: String) -> NSImage? {
        if let cached = imageCache[name] { return cached }
        guard let image = NSImage(contentsOf: Storage.imageURL(name)) else { return nil }
        imageCache[name] = image
        return image
    }

    static func forget(_ name: String) {
        imageCache[name] = nil
    }

    private static func renderText(_ text: String, settings: Settings, factor: CGFloat, scale: CGFloat, maxSize: CGSize) -> RenderedMessage? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        let font = font(settings: settings, size: CGFloat(settings.fontSize) * factor)
        let color = settings.randomColor
            ? NSColor(hue: .random(in: 0...1), saturation: 0.85, brightness: 1, alpha: 1)
            : settings.textColor.nsColor
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center

        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph,
        ]
        if settings.outline {
            // A negative stroke width draws the fill and the outline.
            // The value is a percentage of the font size.
            attributes[.strokeColor] = NSColor.black
            attributes[.strokeWidth] = -3.0
        }

        let string = NSAttributedString(string: text, attributes: attributes)
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let bounds = string.boundingRect(
            with: CGSize(width: maxSize.width, height: .greatestFiniteMagnitude),
            options: options
        )
        // The padding gives space for the outline.
        let padding = ceil(font.pointSize * 0.1) + 2
        let textSize = CGSize(width: ceil(bounds.width), height: ceil(bounds.height))
        let size = CGSize(width: textSize.width + padding * 2, height: textSize.height + padding * 2)

        return draw(size: size, scale: scale, opacity: settings.opacity) {
            string.draw(with: CGRect(origin: CGPoint(x: padding, y: padding), size: textSize), options: options)
        }
    }

    private static func renderImage(_ name: String, settings: Settings, factor: CGFloat, scale: CGFloat, maxSize: CGSize) -> RenderedMessage? {
        guard let source = image(named: name) else { return nil }
        let original = source.size
        guard original.width > 0, original.height > 0 else { return nil }

        // Make the longest side equal to the image size setting. Do not let the image go past the screen.
        let longest = CGFloat(settings.imageSize) * factor
        let fit = min(
            longest / max(original.width, original.height),
            maxSize.width / original.width,
            maxSize.height / original.height
        )
        let size = CGSize(
            width: max(1, (original.width * fit).rounded()),
            height: max(1, (original.height * fit).rounded())
        )

        return draw(size: size, scale: scale, opacity: settings.opacity) {
            source.draw(in: CGRect(origin: .zero, size: size), from: .zero, operation: .sourceOver, fraction: 1)
        }
    }

    /// Makes a bitmap with the size in points and the screen scale. Then it calls the drawing closure.
    /// The opacity applies to all the drawing.
    private static func draw(size: CGSize, scale: CGFloat, opacity: Double, _ body: () -> Void) -> RenderedMessage? {
        let width = Int(ceil(size.width * scale))
        let height = Int(ceil(size.height * scale))
        // BGRA in memory: alpha first, with the bytes in little-endian order.
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard width > 0, height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: space,
                  bitmapInfo: bitmapInfo
              )
        else { return nil }

        context.scaleBy(x: scale, y: scale)
        context.setAlpha(CGFloat(min(max(opacity, 0.01), 1)))
        NSGraphicsContext.saveGraphicsState()
        let graphics = NSGraphicsContext(cgContext: context, flipped: false)
        graphics.imageInterpolation = .high
        NSGraphicsContext.current = graphics
        body()
        NSGraphicsContext.restoreGraphicsState()

        guard let data = context.data else { return nil }
        let bitmap = Bitmap(
            pixels: Data(bytes: data, count: context.bytesPerRow * height),
            width: width,
            height: height,
            bytesPerRow: context.bytesPerRow
        )
        // Use the pixel size for the point size. Thus the layer size matches the bitmap exactly.
        let pointSize = CGSize(width: CGFloat(width) / scale, height: CGFloat(height) / scale)
        return RenderedMessage(bitmap: bitmap, size: pointSize)
    }
}
