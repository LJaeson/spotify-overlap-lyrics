import AppKit
import LyricsCore
import SwiftUI

struct OverlayView: View {
    let model: AppModel
    let preferences: Preferences
    let interaction: OverlayInteraction

    var body: some View {
        // Re-evaluates every frame while playing, so line changes land on time
        // without waiting for the next Spotify poll.
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !model.isPlaying)) { context in
            OverlayCard(content: model.overlayContent(at: context.date), preferences: preferences, cardColor: cardColor)
        }
        .overlay(alignment: .top) {
            if preferences.clickThrough == .handle {
                DragHandle(
                    color: preferences.textColor,
                    visible: interaction.cursorOverOverlay,
                    highlighted: interaction.handleHovered
                )
                .padding(.top, DragHandleMetrics.topMargin)
            }
        }
        .contextMenu {
            OverlayMenuItems(model: model, preferences: preferences)
        }
    }

    /// The colour the card is tinted with, before `backgroundTint` is applied.
    private var cardColor: Color {
        let lightText = preferences.textIsLight
        let neutral = lightText ? Color.black : Color.white
        switch preferences.backgroundColorMode {
        case .neutral:
            return neutral
        case .artwork:
            guard let artwork = model.artworkColor else { return neutral }
            let color = ArtworkColor.background(from: artwork, forLightText: lightText)
            return Color(.sRGB, red: color.red, green: color.green, blue: color.blue)
        case .custom:
            return preferences.customBackgroundColor
        }
    }
}

/// Three hairlines at the top of the card when click-through is "with drag
/// handle": drag them to move the overlay, right-click them for the menu. Hidden
/// until the cursor is over the overlay, then drawn in the text colour at low
/// opacity so they sit just off the background.
private struct DragHandle: View {
    let color: Color
    /// The cursor is over the overlay.
    let visible: Bool
    /// The cursor is on the handle.
    let highlighted: Bool

    var body: some View {
        VStack(spacing: DragHandleMetrics.lineSpacing) {
            ForEach(0..<3, id: \.self) { _ in
                Capsule().frame(width: DragHandleMetrics.lineWidth, height: DragHandleMetrics.lineThickness)
            }
        }
        .foregroundStyle(color.opacity(highlighted ? 0.55 : 0.25))
        .opacity(visible ? 1 : 0)
        .animation(.easeOut(duration: 0.2), value: visible)
        .animation(.easeOut(duration: 0.15), value: highlighted)
    }
}

private struct OverlayCard: View {
    let content: OverlayContent
    let preferences: Preferences
    let cardColor: Color

    private let cornerRadius: CGFloat = 22
    /// Size of the next line (and status details) relative to the main line.
    private let nextScale: CGFloat = 0.56
    /// Size of status messages relative to lyrics.
    private let statusScale: CGFloat = 0.72
    /// Placeholders that reserve height for Latin and CJK text, so the card keeps
    /// one size whether a line is short, long, English or Chinese.
    private let twoLinePlaceholder = "Ág国\nÁg国"
    private let oneLinePlaceholder = "Ág国"

    private var mainFont: Font { preferences.font(size: preferences.fontSize) }
    private var nextFont: Font { preferences.font(size: preferences.fontSize * nextScale) }
    private var statusFont: Font { preferences.font(size: preferences.fontSize * statusScale) }
    private var gap: CGFloat { preferences.fontSize * 0.28 }
    private var currentOpacity: Double { content.isStatus ? 0.75 : 1 }
    private let nextOpacity = 0.5

    var body: some View {
        Group {
            switch preferences.lineAnimation {
            case .scroll: scrollingLines
            case .fade, .none: fixedSlots
            }
        }
        .foregroundStyle(preferences.textColor)
        .multilineTextAlignment(.center)
        .modifier(LegibilityShadow(strength: preferences.textShadow, lightText: preferences.textIsLight))
        .padding(.horizontal, preferences.padding)
        .padding(.top, topPadding)
        .padding(.bottom, preferences.padding * 0.6)
        .frame(width: preferences.overlayWidth)
        .background { background.opacity(preferences.backgroundOpacity) }
        // Also clips lines scrolling out of the top.
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .animation(animation, value: content.current.id)
        .fixedSize()
    }

    /// In drag-handle mode, keep enough room at the top that the handle's lines
    /// never sit on the lyrics, even with very small padding.
    private var topPadding: CGFloat {
        let base = preferences.padding * 0.6
        return preferences.clickThrough == .handle ? max(base, DragHandleMetrics.reservedHeight) : base
    }

    private var animation: Animation? {
        switch preferences.lineAnimation {
        case .scroll: .smooth(duration: 0.45)
        case .fade: .smooth(duration: 0.4)
        case .none: nil
        }
    }

    // MARK: Fade / None

    /// Two fixed slots, main line and next line; each slot's text is swapped in place.
    @ViewBuilder
    private var fixedSlots: some View {
        let fades = preferences.lineAnimation == .fade
        VStack(spacing: gap) {
            ZStack {
                Text(twoLinePlaceholder).font(mainFont).hidden()
                Text(content.current.text)
                    .font(content.isStatus ? statusFont : mainFont)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                    .opacity(currentOpacity)
                    .id(content.current.id)
                    .transition(fades ? AnyTransition(.blurReplace(.upUp)) : .identity)
            }
            if preferences.showNextLine {
                ZStack {
                    Text(oneLinePlaceholder).hidden()
                    Text(content.next?.text ?? "")
                        .lineLimit(1)
                        .opacity(nextOpacity)
                        .id(content.next?.id ?? "")
                        .transition(fades ? .opacity : .identity)
                }
                .font(nextFont)
            }
        }
    }

    // MARK: Scroll up

    private struct ScrollItem: Identifiable {
        let id: String
        let text: String
        let scale: CGFloat
        let opacity: Double
    }

    private var scrollItems: [ScrollItem] {
        var items = [ScrollItem(
            id: content.current.id, text: content.current.text,
            scale: content.isStatus ? statusScale : 1, opacity: currentOpacity
        )]
        if preferences.showNextLine, let next = content.next {
            items.append(ScrollItem(id: next.id, text: next.text, scale: nextScale, opacity: nextOpacity))
        }
        return items
    }

    /// Lines keyed by their own identity: when the line changes, the next line
    /// keeps its view, slides up and grows into the main slot, the old main line
    /// scrolls out of the top, and the new next line rises in from below.
    private var scrollingLines: some View {
        ZStack {
            // Room for a two-line main line and a two-line next line, so the card
            // keeps one size whatever the lyrics.
            VStack(spacing: gap) {
                Text(twoLinePlaceholder).font(mainFont)
                if preferences.showNextLine { Text(twoLinePlaceholder).font(nextFont) }
            }
            .hidden()

            VStack(spacing: gap) {
                ForEach(scrollItems) { item in
                    ScaledLine(text: item.text, font: mainFont, scale: item.scale)
                        .opacity(item.opacity)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .offset(y: preferences.fontSize * 0.8)),
                            removal: .opacity.combined(with: .offset(y: -preferences.fontSize * 1.4))
                        ))
                }
            }
        }
    }

    // MARK: Background

    @ViewBuilder
    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        // The blur and glass match the text: dark behind light text, light behind dark.
        let dark = preferences.textIsLight
        let tint = cardColor.opacity(preferences.backgroundTint)
        Group {
            switch preferences.style {
            case .glass:
                if #available(macOS 26, *) {
                    shape.fill(tint).glassEffect(.regular, in: shape)
                } else {
                    ZStack { BehindWindowBlur(dark: dark); tint }
                }
            case .blur:
                ZStack { BehindWindowBlur(dark: dark); tint }
            case .minimal:
                Color.clear
            }
        }
        .environment(\.colorScheme, dark ? .dark : .light)
        // Crossfade between songs' colours.
        .animation(.easeInOut(duration: 0.8), value: cardColor)
    }
}

/// A line laid out exactly as it would be as the main line (same font, width and
/// line breaks) and then shrunk. Because the layout never changes, a line growing
/// from "next" to "current" is a pure zoom: no rewrapping halfway through.
private struct ScaledLine: View {
    let text: String
    let font: Font
    let scale: CGFloat

    var body: some View {
        ScaledLayout(scale: scale) {
            Text(text)
                .font(font)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
                .scaleEffect(scale)
        }
    }
}

/// Lays its child out at the full proposed width, then takes up only `scale` of
/// the child's height, so the shrunk line doesn't leave a gap below it.
/// Pair with `.scaleEffect(scale)` on the child.
private struct ScaledLayout: Layout {
    var scale: CGFloat

    var animatableData: CGFloat {
        get { scale }
        set { scale = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first, scale > 0 else { return .zero }
        let size = child.sizeThatFits(childProposal(proposal))
        return CGSize(width: size.width, height: size.height * scale)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first, scale > 0 else { return }
        child.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: childProposal(proposal))
    }

    /// Same width as the main line always gets; height undone for the scale.
    private func childProposal(_ proposal: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(width: proposal.width, height: proposal.height.map { $0 / scale })
    }
}

/// A tight shadow plus a soft halo in the opposite colour to the text, which
/// keeps lyrics readable over busy or same-coloured backgrounds.
private struct LegibilityShadow: ViewModifier {
    let strength: Double
    let lightText: Bool

    func body(content: Content) -> some View {
        let color = lightText ? Color.black : Color.white
        content
            .shadow(color: color.opacity(min(1, strength * 1.3)), radius: 0.8)
            .shadow(color: color.opacity(strength * 0.8), radius: 5)
    }
}

/// Frosted blur of whatever is behind the window (other apps, the desktop).
private struct BehindWindowBlur: NSViewRepresentable {
    let dark: Bool

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        // Without this the blur turns flat grey whenever another app is active,
        // which for an overlay is always.
        view.state = .active
        configure(view)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        configure(view)
    }

    private func configure(_ view: NSVisualEffectView) {
        view.material = dark ? .hudWindow : .popover
        view.appearance = NSAppearance(named: dark ? .vibrantDark : .vibrantLight)
    }
}

/// Shared by the overlay's right-click menu and the menu bar menu.
struct OverlayMenuItems: View {
    let model: AppModel
    @Bindable var preferences: Preferences

    var body: some View {
        Section("Timing (\(timingLabel))") {
            Button("Show Lyrics Earlier") { model.nudgeTiming(byMs: 250) }
            Button("Show Lyrics Later") { model.nudgeTiming(byMs: -250) }
            Button("Reset Timing") { preferences.timingOffsetMs = 0 }
                .disabled(preferences.timingOffsetMs == 0)
        }
        Divider()
        Picker("Line Animation", selection: $preferences.lineAnimation) {
            ForEach(LineAnimation.allCases) { Text($0.title).tag($0) }
        }
        Picker("Click Through", selection: $preferences.clickThrough) {
            ForEach(ClickThroughMode.allCases) { Text($0.title).tag($0) }
        }
        Button("Reload Lyrics") { model.reloadLyrics() }
            .disabled(model.playback.track == nil)
        Divider()
        Button("Settings…") { model.showSettings() }
        Button("Quit Lyrics Overlay") { NSApp.terminate(nil) }
    }

    private var timingLabel: String {
        let seconds = Double(preferences.timingOffsetMs) / 1000
        if preferences.timingOffsetMs == 0 { return "in sync" }
        return String(format: "%+.2f s", seconds)
    }
}
