import AppKit
import RimeEngine

/// Manages the non-activating floating `NSPanel` hosting `CandidatePanelView`.
///
/// Incorporates macOS 26+ IME lessons:
/// - Orders the panel front once and hides via `alphaValue = 0` + `ignoresMouseEvents = true`
///   instead of repeatedly calling `orderOut`, avoiding macOS 26+ CoreSpotlight window-list churn.
/// - Anchors reliably across multi-monitor setups with bottom→top cursor flip and screen clamping.
@MainActor
public final class CandidatePanelController {
    private let panel: NSPanel
    private let contentView = CandidatePanelView()
    private var hasOrderedFront = false
    private var isVisible = false

    public var appearance: LiquidAppearance = .default

    public weak var interactionDelegate: CandidatePanelInteractionDelegate? {
        get { contentView.interactionDelegate }
        set { contentView.interactionDelegate = newValue }
    }

    public init(appearance: LiquidAppearance = .default) {
        self.appearance = appearance

        let styleMask: NSWindow.StyleMask = [.borderless, .nonactivatingPanel]
        let p = NSPanel(
            contentRect: NSRect(x: -10000, y: -10000, width: 200, height: 42),
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        // NSGlassEffectView renders its own native macOS 26 optical shadow & rim highlight
        p.hasShadow = false
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 1)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.alphaValue = 0
        p.ignoresMouseEvents = true
        p.contentView = contentView

        self.panel = p
    }

    /// Show or update the candidate panel anchored to `caretRect` in global screen coordinates.
    public func show(snapshot: CompositionSnapshot, at caretRect: CGRect) {
        guard snapshot.isComposing else {
            hide()
            return
        }

        let panelSize = contentView.update(
            snapshot: snapshot,
            appearance: appearance,
            animated: isVisible
        )

        let screen = screenContaining(rect: caretRect) ?? NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let targetFrame = LiquidGeometry.placePanel(
            size: panelSize,
            caretRect: caretRect,
            visibleFrame: visibleFrame
        )

        panel.setFrame(targetFrame, display: true)
        panel.ignoresMouseEvents = false

        if !hasOrderedFront {
            panel.orderFrontRegardless()
            hasOrderedFront = true
        }

        if !isVisible {
            isVisible = true
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.09
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1.0
            }
        } else {
            panel.alphaValue = 1.0
        }
    }

    /// Hide the candidate panel cleanly without triggering macOS 26+ CoreSpotlight window churn.
    public func hide(immediate: Bool = false) {
        guard isVisible || panel.alphaValue > 0 else { return }
        isVisible = false
        panel.ignoresMouseEvents = true

        if immediate {
            panel.alphaValue = 0
        } else {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.07
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0
            }
        }
    }

    private func screenContaining(rect: CGRect) -> NSScreen? {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        if let exact = NSScreen.screens.first(where: { $0.frame.contains(center) }) {
            return exact
        }
        return NSScreen.screens.first(where: { $0.frame.intersects(rect) })
    }
}
