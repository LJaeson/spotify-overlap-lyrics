import SwiftUI

/// The menu under the menu bar icon.
struct MenuBarContent: View {
    @Bindable var model: AppModel
    let preferences: Preferences

    var body: some View {
        nowPlaying
        Divider()
        Toggle("Show Lyrics", isOn: $model.overlayVisible)
        OverlayMenuItems(model: model, preferences: preferences)
    }

    @ViewBuilder
    private var nowPlaying: some View {
        switch model.spotifyState {
        case .notRunning:
            Text("Spotify isn't running")
        case .awaitingPermission:
            Text("Waiting for permission to read Spotify")
        case .permissionDenied:
            Text("Needs permission to read Spotify")
            Button("Open Automation Settings…") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
            }
        case .failed(let message):
            Text(message)
        case .running:
            if let track = model.playback.track {
                Text(track.title)
                Text(track.artist)
            } else {
                Text("Nothing playing")
            }
        }
    }
}
