import AppKit

@main
@MainActor
enum SubliminalApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // The application keeps only a weak reference to its delegate. This call keeps the delegate alive.
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
