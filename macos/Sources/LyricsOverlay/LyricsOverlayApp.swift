import AppKit
import SwiftUI

@main
struct LyricsOverlayApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("Lyrics Overlay", systemImage: "music.note.list") {
            MenuBarContent(model: appDelegate.model, preferences: appDelegate.preferences)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let preferences: Preferences
    let model: AppModel
    private var overlay: OverlayController?
    private var settings: SettingsWindowController?

    override init() {
        preferences = Preferences()
        model = AppModel(preferences: preferences)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Info.plist sets LSUIElement for the bundled app; this covers `swift run`.
        NSApp.setActivationPolicy(.accessory)

        let settings = SettingsWindowController(model: model)
        model.showSettings = { settings.show() }
        self.settings = settings

        overlay = OverlayController(model: model, preferences: preferences)
        model.start()
    }
}
