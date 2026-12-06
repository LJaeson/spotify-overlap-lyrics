import AppKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    let model: AppModel
    @Bindable var preferences: Preferences

    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginItemError: String?

    var body: some View {
        Form {
            Section("Lyrics") {
                Picker("Font", selection: $preferences.fontFamily) {
                    ForEach(SystemFontChoice.allCases) { Text($0.title).tag($0.rawValue) }
                    Divider()
                    ForEach(Self.fontFamilies, id: \.self) { Text($0).tag($0) }
                }
                Picker("Weight", selection: $preferences.fontWeight) {
                    ForEach(FontWeightOption.allCases) { Text($0.title).tag($0) }
                }
                ColorPicker("Text color", selection: $preferences.textColor, supportsOpacity: false)
                LabeledSlider("Text size", value: $preferences.fontSize, in: 16...56, step: 1) {
                    "\(Int($0)) pt"
                }
                LabeledSlider("Text shadow", value: $preferences.textShadow, in: 0...1, step: 0.05, format: percent)
                Toggle("Show the next line", isOn: $preferences.showNextLine)
                Picker("Line change", selection: $preferences.lineAnimation) {
                    ForEach(LineAnimation.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section {
                Picker("Style", selection: $preferences.style) {
                    ForEach(OverlayStyle.allCases) { Text($0.title).tag($0) }
                }
                LabeledSlider("Width", value: $preferences.overlayWidth, in: 320...1200, step: 10) {
                    "\(Int($0)) pt"
                }
                LabeledSlider("Padding", value: $preferences.padding, in: 4...60, step: 1) {
                    "\(Int($0)) pt"
                }
                if preferences.style != .minimal {
                    Picker("Background color", selection: $preferences.backgroundColorMode) {
                        ForEach(BackgroundColorMode.allCases) { Text($0.title).tag($0) }
                    }
                    if preferences.backgroundColorMode == .custom {
                        ColorPicker("Custom color", selection: $preferences.customBackgroundColor, supportsOpacity: false)
                    }
                    LabeledSlider(preferences.backgroundColorMode == .neutral ? "Background tint" : "Color strength",
                                  value: $preferences.backgroundTint, in: 0...1, step: 0.05, format: percent)
                    LabeledSlider("Background opacity", value: $preferences.backgroundOpacity, in: 0...1, step: 0.05,
                                  format: percent)
                }
                Button("Reset Appearance") { preferences.resetAppearance() }
            } header: {
                Text("Card")
            } footer: {
                Text("“Match song” takes the colour from the album cover, like Spotify's lyrics view. If lyrics are hard to read over bright windows, raise the tint or the text shadow.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Behavior") {
                Picker("Click through", selection: $preferences.clickThrough) {
                    ForEach(ClickThroughMode.allCases) { Text($0.title).tag($0) }
                }
                Text(clickThroughExplanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Hide 3 seconds after Spotify stops playing", isOn: $preferences.hideWhenNotPlaying)
                Toggle("Open at login", isOn: $openAtLogin)
                    .onChange(of: openAtLogin) { _, enabled in setOpenAtLogin(enabled) }
                if let loginItemError {
                    Text(loginItemError).font(.caption).foregroundStyle(.red)
                }
            }

            Section {
                Stepper(value: $preferences.timingOffsetMs, in: -5000...5000, step: 100) {
                    LabeledContent("Lyrics offset", value: String(format: "%+.1f s", Double(preferences.timingOffsetMs) / 1000))
                }
            } header: {
                Text("Timing")
            } footer: {
                Text("Positive values show lyrics earlier. Use this if lines consistently arrive late or early.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Lyrics Source") {
                LabeledContent("Source") {
                    Link("LRCLIB", destination: URL(string: "https://lrclib.net")!)
                }
                HStack {
                    Button("Reload Current Song") { model.reloadLyrics() }
                        .disabled(model.playback.track == nil)
                    Button("Clear Cache") { model.clearCache() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 720)
    }

    private var clickThroughExplanation: String {
        switch preferences.clickThrough {
        case .off: "Drag the lyrics to move them; right-click for options."
        case .on: "Clicks go to the window underneath. Use the menu bar icon for options."
        case .handle: "Clicks go through the lyrics. Drag the small handle above them to move, or right-click it for options."
        }
    }

    private func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }

    /// Installed font families, minus hidden system ones (names starting with ".").
    private static let fontFamilies: [String] = NSFontManager.shared.availableFontFamilies
        .filter { !$0.hasPrefix(".") }
        .sorted { $0.localizedStandardCompare($1) == .orderedAscending }

    private func setOpenAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginItemError = nil
        } catch {
            loginItemError = error.localizedDescription
            openAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

private struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String

    init(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double,
         format: @escaping (Double) -> String) {
        self.title = title
        _value = value
        self.range = range
        self.step = step
        self.format = format
    }

    var body: some View {
        LabeledContent(title) {
            HStack {
                Slider(value: $value, in: range, step: step)
                Text(format(value))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 52, alignment: .trailing)
            }
        }
    }
}

/// A plain window for settings. A SwiftUI `Settings` scene would be the usual
/// choice, but menu bar apps can't reliably bring it to the front.
@MainActor
final class SettingsWindowController {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) {
        self.model = model
    }

    func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView(model: model, preferences: model.preferences))
            let window = NSWindow(contentViewController: hosting)
            window.title = "Lyrics Overlay Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
