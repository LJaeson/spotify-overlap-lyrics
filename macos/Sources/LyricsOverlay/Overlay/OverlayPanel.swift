import AppKit
import Observation
import os
import SwiftUI

/// The drag handle drawn at the top centre of the card in "with drag handle"
/// mode. Shared by the view that draws it and the controller that hit-tests it.
enum DragHandleMetrics {
    static let lineWidth: CGFloat = 12
    static let lineThickness: CGFloat = 1.5
    static let lineSpacing: CGFloat = 1.5
    /// From the card's top edge to the first line.
    static let topMargin: CGFloat = 3.5
    /// Minimum space above the lyrics in handle mode, so the lines never sit on them.
    static let reservedHeight: CGFloat = 12
    /// The clickable area, larger than the lines so they're easy to grab.
    static let hitWidth: CGFloat = 36
    static let hitHeight: CGFloat = 14
}

/// Pointer state the overlay's SwiftUI content reacts to.
@MainActor @Observable
final class OverlayInteraction {
    /// The cursor is somewhere over the overlay, so the handle should show.
    var cursorOverOverlay = false
    /// The cursor is on the handle itself.
    var handleHovered = false
}

/// A borderless panel that floats above everything, including full-screen apps,
/// follows you across Spaces, and never takes focus from the app you're using.
final class OverlayPanel: NSPanel {
    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 100),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        // Panels hide when their app deactivates by default, and a menu bar app
        // is almost never the active app.
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        // Showing and hiding fade via alphaValue in OverlayController instead.
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Left-drag anywhere moves the panel. Done here rather than with
    /// `isMovableByWindowBackground` because SwiftUI's hosting view swallows the
    /// mouse-down before the window sees it.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            performDrag(with: event)
            return
        }
        super.sendEvent(event)
    }
}

/// Owns the overlay panel and keeps it in sync with the model and preferences.
@MainActor
final class OverlayController {
    private static let frameName = "LyricsOverlayPanel"
    /// How long Spotify must stay stopped before "hide when not playing" kicks in,
    /// so skipping a track or a quick pause doesn't make the overlay blink.
    private static let pauseHideDelay: Duration = .seconds(2)
    private static let fadeInDuration: TimeInterval = 0.25
    private static let fadeOutDuration: TimeInterval = 0.45
    private static let log = Logger(subsystem: "com.ljaeson.lyrics-overlay", category: "overlay")

    private let panel = OverlayPanel()
    private let model: AppModel
    private let preferences: Preferences
    private let interaction = OverlayInteraction()
    private var hoverTimer: Timer?
    /// Whether the overlay should be on screen. It stays on screen while fading out.
    private var shown = false
    private var pendingHide: Task<Void, Never>?

    init(model: AppModel, preferences: Preferences) {
        self.model = model
        self.preferences = preferences

        let hostingView = NSHostingView(
            rootView: OverlayView(model: model, preferences: preferences, interaction: interaction)
        )
        // Let the SwiftUI content decide the panel's size.
        hostingView.sizingOptions = [.intrinsicContentSize, .minSize, .maxSize]
        panel.contentView = hostingView
        panel.setContentSize(hostingView.fittingSize)

        if !panel.setFrameUsingName(Self.frameName) || !isOnScreen(panel.frame) {
            placeAtDefaultPosition()
        }
        panel.setFrameAutosaveName(Self.frameName)

        observe()
    }

    /// Re-applies window state whenever anything `apply()` reads changes.
    private func observe() {
        withObservationTracking {
            apply()
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
    }

    private func apply() {
        if !model.overlayVisible {
            // Hidden on request: go now.
            cancelPendingHide()
            setShown(false)
        } else if preferences.hideWhenNotPlaying && !model.isPlaying {
            hideAfterDelay()
        } else {
            cancelPendingHide()
            setShown(true)
        }

        switch preferences.clickThrough {
        case .off:
            panel.ignoresMouseEvents = false
        case .on:
            panel.ignoresMouseEvents = true
        case .handle:
            panel.ignoresMouseEvents = !isCursorOverHandle
        }
        trackHandleHover(shown && preferences.clickThrough == .handle)
    }

    // MARK: Showing and hiding

    /// Starts the countdown to hide, unless one is already running. `apply()`
    /// runs on every playback update, so this must not restart the countdown.
    private func hideAfterDelay() {
        guard shown, pendingHide == nil else { return }
        pendingHide = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.pauseHideDelay)
            guard !Task.isCancelled, let self else { return }
            self.pendingHide = nil
            self.setShown(false)
            self.trackHandleHover(false)
        }
    }

    private func cancelPendingHide() {
        pendingHide?.cancel()
        pendingHide = nil
    }

    private func setShown(_ visible: Bool) {
        guard visible != shown else { return }
        shown = visible
        Self.log.info("Overlay \(visible ? "fading in" : "fading out", privacy: .public)")
        let panel = panel
        if visible {
            if !panel.isVisible {
                panel.alphaValue = 0
                panel.orderFrontRegardless()
            }
            // Also reverses a fade-out that's still running.
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.fadeInDuration
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
            }
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.fadeOutDuration
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0
            } completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    // Shown again while fading out: leave it on screen.
                    guard let self, !self.shown else { return }
                    self.panel.orderOut(nil)
                }
            }
        }
    }

    // MARK: Drag handle

    /// A window can only ignore clicks entirely or not at all, so in handle mode
    /// we watch the pointer and accept clicks only while it's over the handle.
    private func trackHandleHover(_ enabled: Bool) {
        if enabled, hoverTimer == nil {
            let timer = Timer(timeInterval: 1.0 / 20, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateHandleHover() }
            }
            // `.common` keeps it running while a drag or a menu is being tracked.
            RunLoop.main.add(timer, forMode: .common)
            hoverTimer = timer
        } else if !enabled, let timer = hoverTimer {
            timer.invalidate()
            hoverTimer = nil
            interaction.cursorOverOverlay = false
            interaction.handleHovered = false
        }
    }

    private func updateHandleHover() {
        let overOverlay = panel.frame.contains(NSEvent.mouseLocation)
        let overHandle = overOverlay && isCursorOverHandle
        if panel.ignoresMouseEvents == overHandle { panel.ignoresMouseEvents = !overHandle }
        if interaction.cursorOverOverlay != overOverlay { interaction.cursorOverOverlay = overOverlay }
        if interaction.handleHovered != overHandle { interaction.handleHovered = overHandle }
    }

    /// The handle sits centred along the top edge of the panel.
    private var isCursorOverHandle: Bool {
        let frame = panel.frame
        let handle = NSRect(
            x: frame.midX - DragHandleMetrics.hitWidth / 2,
            y: frame.maxY - DragHandleMetrics.hitHeight,
            width: DragHandleMetrics.hitWidth,
            height: DragHandleMetrics.hitHeight
        )
        return handle.contains(NSEvent.mouseLocation)
    }

    // MARK: Position

    /// Bottom centre of the main screen, clear of the Dock.
    private func placeAtDefaultPosition() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2, y: visible.minY + 72))
    }

    /// A saved position can end up off-screen after a display is unplugged.
    private func isOnScreen(_ frame: NSRect) -> Bool {
        NSScreen.screens.contains { $0.visibleFrame.intersects(frame) }
    }
}
