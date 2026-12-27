import AppKit
import SwiftUI

/// Shows the pill at the bottom of a screen without taking focus from the app being typed in.
@MainActor
final class PillPanel {
    /// Clear space around the capsule where its shadow is drawn.
    private static let shadowMargin: CGFloat = 16
    private static let bottomGap: CGFloat = 24
    private static let fadeDuration: TimeInterval = 0.15

    private let panel = NonKeyPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private var screen: NSScreen?
    /// Tells a fade out that a later `show` has taken the panel back.
    private var generation = 0

    init() {
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isExcludedFromWindowsMenu = true
        panel.animationBehavior = .none
    }

    func show(model: PillModel, on screen: NSScreen) {
        self.screen = screen
        generation += 1

        let root = PillView(model: model)
            .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
            .padding(Self.shadowMargin)
            .fixedSize()
            .onGeometryChange(for: CGSize.self, of: \.size) { [weak self] size in
                self?.place(size)
            }
        let host = FirstClickHostingView(rootView: root)
        let size = host.fittingSize
        // The panel is sized and centred here, not by the hosting view.
        host.sizingOptions = []
        panel.contentView = host
        place(size)

        if !panel.isVisible { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        fade(to: 1)
    }

    func hide() {
        generation += 1
        let hiding = generation
        fade(to: 0) { [weak self] in
            guard let self, generation == hiding else { return }
            panel.orderOut(nil)
            panel.contentView = nil
        }
    }

    private func place(_ size: CGSize) {
        guard let visible = screen?.visibleFrame, size.width > 0 else { return }
        let origin = CGPoint(
            x: (visible.midX - size.width / 2).rounded(),
            y: visible.minY + Self.bottomGap - Self.shadowMargin)
        panel.setFrame(CGRect(origin: origin, size: size), display: true)
    }

    private func fade(to alpha: CGFloat, completion: (@MainActor @Sendable () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fadeDuration
            panel.animator().alphaValue = alpha
        } completionHandler: {
            MainActor.assumeIsolated { completion?() }
        }
    }
}

private final class NonKeyPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
