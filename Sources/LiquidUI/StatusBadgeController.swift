import AppKit

/// Compact Liquid Glass capsule HUD displaying brief input mode or deploy transitions
/// (e.g. "中", "A", "雾凇拼音", "已部署") near the text cursor with auto-dismiss.
@MainActor
public final class StatusBadgeController {
    private let panel: NSPanel
    private let hostView = NSView()
    private let glassView = LiquidGlassSurfaceView(blendingMode: .behindWindow)
    private let labelField = NSTextField(labelWithString: "")
    private var dismissWorkItem: DispatchWorkItem?
    private var hasOrderedFront = false

    public var appearance: LiquidAppearance = .default

    public init(appearance: LiquidAppearance = .default) {
        self.appearance = appearance

        let p = NSPanel(
            contentRect: NSRect(x: -10000, y: -10000, width: 92, height: 80),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 2)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        p.hidesOnDeactivate = false
        p.ignoresMouseEvents = true
        p.alphaValue = 0

        hostView.wantsLayer = true
        hostView.clipsToBounds = false
        hostView.layer?.backgroundColor = NSColor.clear.cgColor

        glassView.autoresizingMask = []
        glassView.configure(
            cornerRadius: 16,
            tintPreset: appearance.tintPreset
        )
        hostView.addSubview(glassView)

        labelField.alignment = .center
        labelField.font = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
        labelField.textColor = .labelColor
        labelField.isBordered = false
        labelField.drawsBackground = false
        glassView.contentView.addSubview(labelField)

        p.contentView = hostView
        self.panel = p
        syncSystemAppearance()
    }

    public func syncSystemAppearance() {
        let resolved = appearance.colorScheme.resolvedNSAppearance()
        if panel.appearance?.name != resolved?.name {
            panel.appearance = resolved
        }
    }

    public func show(message: String, near caretRect: CGRect, duration: TimeInterval = 0.95) {
        dismissWorkItem?.cancel()
        syncSystemAppearance()

        labelField.stringValue = message
        labelField.sizeToFit()

        let padX: CGFloat = message.count <= 1 ? 12 : 14
        let height: CGFloat = 32
        let width = max(height, ceil(labelField.frame.width + padX * 2))
        let size = CGSize(width: width, height: height)

        let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: caretRect.midX, y: caretRect.midY)) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let capsuleFrame = LiquidGeometry.placePanel(size: size, caretRect: caretRect, visibleFrame: visibleFrame, gap: 6)

        let margin = LiquidGlassSurfaceView.shadowMargin
        let windowFrame = capsuleFrame.insetBy(dx: -margin, dy: -margin)

        panel.setFrame(windowFrame, display: true)
        hostView.frame = CGRect(origin: .zero, size: windowFrame.size)
        glassView.frame = CGRect(x: margin, y: margin, width: size.width, height: size.height)
        glassView.configure(
            cornerRadius: height / 2.0,
            tintPreset: appearance.tintPreset
        )
        labelField.frame = CGRect(
            x: floor((width - labelField.frame.width) / 2),
            y: floor((height - labelField.frame.height) / 2),
            width: labelField.frame.width,
            height: labelField.frame.height
        )
        if !hasOrderedFront {
            panel.orderFrontRegardless()
            hasOrderedFront = true
        }

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.10
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1.0
        }

        let work = DispatchWorkItem { [weak self] in
            self?.hide()
        }
        dismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    public func hide() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        }
    }
}
