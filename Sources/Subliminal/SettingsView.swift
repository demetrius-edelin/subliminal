import SwiftUI
import UniformTypeIdentifiers

/// The settings window.
struct SettingsView: View {
    @ObservedObject var model: AppModel
    let controller: FlashController

    @MainActor private static let fontFamilies = NSFontManager.shared.availableFontFamilies.sorted()

    var body: some View {
        VStack(spacing: 0) {
            Form {
                messagesSection
                timingSection
                placementSection
                textSection
                appearanceSection
                pauseSection
                generalSection
            }
            .formStyle(.grouped)

            Divider()
            controlBar
                .padding(12)
        }
        .frame(minWidth: 540, minHeight: 620)
    }

    // MARK: - Messages

    private var messagesSection: some View {
        Section {
            if model.settings.items.isEmpty {
                Text("There are no messages. Add a text or an image.")
                    .foregroundStyle(.secondary)
            }
            ForEach(model.settings.items) { item in
                messageRow(item)
            }
            HStack {
                Button("Add Text") { model.addText() }
                Button("Add Images…") { pickImages() }
                Button("Import Text File…") { pickTextFiles() }
                Spacer()
                let active = model.settings.items.filter(\.enabled).count
                Text("\(active) of \(model.settings.items.count) on")
                    .foregroundStyle(.secondary)
            }
            Text("You can also drag images and text files here. A text file gives one message for each line. The app ignores empty lines and lines that start with #.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } header: {
            Text("Messages")
        }
        .onDrop(of: [.fileURL], isTargeted: nil, perform: dropFiles)
    }

    @ViewBuilder
    private func messageRow(_ item: MessageItem) -> some View {
        let binding = itemBinding(item.id)
        HStack(spacing: 10) {
            Toggle("", isOn: binding.enabled)
                .labelsHidden()
                .help("Include this message")
            switch item.kind {
            case .text:
                Image(systemName: "textformat")
                    .frame(width: 32, height: 32)
                    .foregroundStyle(.secondary)
                TextField("Message text", text: binding.text)
                    .textFieldStyle(.roundedBorder)
            case .image:
                thumbnail(item.imageFile)
                Text(item.imageName.isEmpty ? "Image" : item.imageName)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button("Replace…") { pickReplacement(for: item.id) }
                    .buttonStyle(.borderless)
                    .help("Replace this image with a different image")
            }
            Button {
                model.removeItem(id: item.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("Remove this message")
        }
    }

    @ViewBuilder
    private func thumbnail(_ name: String) -> some View {
        if let image = Renderer.image(named: name) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 32, height: 32)
        } else {
            Image(systemName: "exclamationmark.triangle")
                .frame(width: 32, height: 32)
                .help("The image file is missing")
        }
    }

    /// Finds the item by its ID each time. Thus the binding stays safe after the user removes a different item.
    private func itemBinding(_ id: UUID) -> Binding<MessageItem> {
        Binding(
            get: { model.settings.items.first { $0.id == id } ?? MessageItem(kind: .text) },
            set: { newValue in
                if let index = model.settings.items.firstIndex(where: { $0.id == id }) {
                    model.settings.items[index] = newValue
                }
            }
        )
    }

    private func pickImages() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK {
            model.addImages(panel.urls)
        }
    }

    private func pickTextFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.plainText]
        if panel.runModal() == .OK {
            panel.urls.forEach(model.importTextFile)
        }
    }

    private func pickReplacement(for id: UUID) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let url = panel.url {
            model.replaceImage(id: id, with: url)
        }
    }

    private func dropFiles(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in model.importFiles([url]) }
            }
        }
        return true
    }

    // MARK: - Timing

    private var timingSection: some View {
        Section {
            LabeledContent("Show each message for") {
                HStack {
                    TextField("", value: $model.settings.durationFrames, format: .number)
                        .frame(width: 56)
                        .multilineTextAlignment(.trailing)
                    Stepper("", value: $model.settings.durationFrames, in: 1...600)
                        .labelsHidden()
                    Text(durationLabel)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            Text(refreshNote)
                .font(.caption)
                .foregroundStyle(.secondary)

            LabeledContent("Time between messages") {
                HStack {
                    TextField("", value: $model.settings.intervalMin, format: .number.precision(.fractionLength(0...2)))
                        .frame(width: 56)
                        .multilineTextAlignment(.trailing)
                    Text("to")
                    TextField("", value: $model.settings.intervalMax, format: .number.precision(.fractionLength(0...2)))
                        .frame(width: 56)
                        .multilineTextAlignment(.trailing)
                    Text("seconds")
                }
            }

            Picker("Order", selection: $model.settings.order) {
                ForEach(Order.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            Text(orderNote)
                .font(.caption)
                .foregroundStyle(.secondary)
        } header: {
            Text("Timing")
        }
    }

    private var orderNote: String {
        switch model.settings.order {
        case .random: "Random selects any message each time. A message can come again soon."
        case .shuffle: "Shuffle shows each message one time before any message comes again."
        case .sequential: "In sequence shows the messages in the list order."
        }
    }

    private var refreshNote: String {
        let base = "One frame is the shortest possible time. The time in ms uses the primary screen (\(model.refreshRate) Hz, 1 frame = \(format(model.frameMs)) ms)."
        guard model.screenRates.count > 1 else { return base }
        return base + " Each screen counts frames at its own rate: " + model.screenRates.joined(separator: " · ") + "."
    }

    private var durationLabel: String {
        let frames = max(1, model.settings.durationFrames)
        let unit = frames == 1 ? "frame" : "frames"
        return "\(unit) ≈ \(format(Double(frames) * model.frameMs)) ms"
    }

    // MARK: - Placement

    private var placementSection: some View {
        Section {
            Picker("Position", selection: $model.settings.placement) {
                ForEach(Placement.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("Screens", selection: $model.settings.screenMode) {
                ForEach(ScreenMode.allCases) { Text($0.label).tag($0) }
            }
        } header: {
            Text("Placement")
        }
    }

    // MARK: - Text

    private var textSection: some View {
        Section {
            Picker("Font", selection: $model.settings.fontFamily) {
                ForEach(Self.fontFamilies, id: \.self) { Text($0).tag($0) }
            }
            LabeledContent("Size") {
                HStack {
                    Slider(value: $model.settings.fontSize, in: 8...300)
                    Text("\(Int(model.settings.fontSize)) pt")
                        .monospacedDigit()
                        .frame(width: 52, alignment: .trailing)
                }
            }
            Toggle("Bold", isOn: $model.settings.bold)
            ColorPicker("Color", selection: colorBinding, supportsOpacity: false)
                .disabled(model.settings.randomColor)
            Toggle("Random color for each message", isOn: $model.settings.randomColor)
            Toggle("Dark outline (easier to see on light backgrounds)", isOn: $model.settings.outline)
            preview
        } header: {
            Text("Text")
        }
    }

    private var colorBinding: Binding<Color> {
        Binding(
            get: { Color(nsColor: model.settings.textColor.nsColor) },
            set: { model.settings.textColor = RGBA(NSColor($0)) }
        )
    }

    private var preview: some View {
        let sample = model.settings.items.first { $0.kind == .text && !$0.text.isEmpty }?.text ?? "Sample text"
        let size = min(model.settings.fontSize, 56)
        let font = Renderer.font(settings: model.settings, size: size)
        let color = model.settings.randomColor ? Color.orange : Color(nsColor: model.settings.textColor.nsColor)
        return Text(sample)
            .font(Font(font as CTFont))
            .foregroundStyle(color)
            .shadow(color: model.settings.outline ? .black : .clear, radius: 1)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(
                LinearGradient(colors: [.gray.opacity(0.25), .gray.opacity(0.6)], startPoint: .leading, endPoint: .trailing),
                in: RoundedRectangle(cornerRadius: 6)
            )
            .opacity(model.settings.opacity)
    }

    // MARK: - Appearance

    private var appearanceSection: some View {
        Section {
            LabeledContent("Image size (longest side)") {
                HStack {
                    Slider(value: $model.settings.imageSize, in: 32...2000)
                    Text("\(Int(model.settings.imageSize)) pt")
                        .monospacedDigit()
                        .frame(width: 60, alignment: .trailing)
                }
            }
            LabeledContent("Opacity") {
                HStack {
                    Slider(value: $model.settings.opacity, in: 0.05...1)
                    Text("\(Int((model.settings.opacity * 100).rounded())) %")
                        .monospacedDigit()
                        .frame(width: 52, alignment: .trailing)
                }
            }
            Toggle("Random size for each message (50% to 150%)", isOn: $model.settings.randomSize)
        } header: {
            Text("Appearance")
        }
    }

    // MARK: - Automatic pause

    private var pauseSection: some View {
        Section {
            Toggle("Pause while an app uses the camera", isOn: $model.settings.pauseForCamera)
            Toggle("Pause while an app uses the microphone", isOn: $model.settings.pauseForMicrophone)
            Toggle("Pause while a full-screen app is in front", isOn: $model.settings.pauseForFullScreen)
            Text("macOS does not tell apps about screen sharing. The camera and microphone checks stop the messages during video calls. Test Flash and Slow Preview ignore these settings.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } header: {
            Text("Automatic Pause")
        }
    }

    // MARK: - General

    private var generalSection: some View {
        Section {
            Toggle("Start at login", isOn: Binding(
                get: { model.startAtLogin },
                set: { model.setStartAtLogin($0) }
            ))
            Toggle("Start messages automatically", isOn: $model.settings.startOnLaunch)
                .help("Start the messages each time the app opens.")
            Text("Copy the app to the Applications folder before you turn on Start at login. macOS starts the app from its location at that time.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } header: {
            Text("General")
        }
    }

    // MARK: - Controls

    private var controlBar: some View {
        HStack {
            Button(model.running ? "Stop" : "Start") { controller.toggle() }
                .buttonStyle(.borderedProminent)
                .frame(minWidth: 70)
            Button("Test Flash") { controller.flash(frames: model.settings.durationFrames) }
                .help("Show one message with the current duration.")
            Button("Slow Preview") { controller.flash(frames: model.refreshRate) }
                .help("Show one message for one second. Use this to examine the look.")
            Spacer()
            Text(statusText)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
        }
    }

    private var statusText: String {
        if !model.status.isEmpty { return model.status }
        var parts = [model.running ? "Running" : "Stopped"]
        if model.running, let reason = model.pauseReason {
            parts = ["Paused (\(reason))"]
        }
        if let ms = model.lastFlashMs {
            parts.append("last flash \(format(ms)) ms")
        }
        if model.droppedFlashes > 0 {
            parts.append("\(model.droppedFlashes) of \(model.shownFlashes + model.droppedFlashes) dropped")
        }
        return parts.joined(separator: " · ")
    }

    private func format(_ value: Double) -> String {
        String(format: "%.1f", value)
    }
}
