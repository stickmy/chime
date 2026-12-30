import AppKit
import QuartzCore
import RimeEngine

/// Interaction callbacks emitted by `CandidatePanelView` back to the controller or preview sandbox.
@MainActor
public protocol CandidatePanelInteractionDelegate: AnyObject {
    func candidatePanelDidSelect(index: Int)
    func candidatePanelDidHover(index: Int)
    func candidatePanelDidRequestPageChange(backward: Bool)
}

/// Core Liquid Glass candidate renderer built on `LiquidGlassSurfaceView`.
///
/// Architecture highlights:
/// - Outer `LiquidGlassSurfaceView` supplies always-active backdrop blur, directional specular
///   rim lighting, and an even-odd un-muddied elevation shadow that never degrades in a
///   non-activating IME `NSPanel`.
/// - Highlight pill is a dedicated `CALayer` with continuous corner curvature animated via an
///   interruptible `CASpringAnimation` so rapid typing stays zero-lag yet physically fluid.
/// - Text, tabular index digits, comments, and paging chevrons render cleanly on top via a
///   lightweight transparent content view.
@MainActor
public final class CandidatePanelView: NSView {
    public weak var interactionDelegate: CandidatePanelInteractionDelegate?

    private let glassView: LiquidGlassSurfaceView
    private let stageView = NSView()
    private let hoverPillLayer = CALayer()
    private let highlightPillLayer = CALayer()
    private let foregroundView = CandidateForegroundView()

    private var snapshot: CompositionSnapshot = .empty
    private var liquidAppearance: LiquidAppearance = .default
    private var currentLayout: LiquidGeometry.PanelLayout?
    private var hoveredCandidateIndex: Int?
    private var hoveredPaging: PagingHover = .none
    private var trackingArea: NSTrackingArea?

    private enum PagingHover: Equatable {
        case none, prev, next
    }

    public init(
        frame frameRect: NSRect = .zero,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    ) {
        self.glassView = LiquidGlassSurfaceView(blendingMode: blendingMode)
        super.init(frame: frameRect)
        setupHierarchy()
    }

    public required init?(coder: NSCoder) {
        self.glassView = LiquidGlassSurfaceView(blendingMode: .behindWindow)
        super.init(coder: coder)
        setupHierarchy()
    }

    private func setupHierarchy() {
        wantsLayer = true
        clipsToBounds = false
        layer?.masksToBounds = false
        layer?.backgroundColor = NSColor.clear.cgColor

        // Never use autoresizingMask here: frames are owned deterministically by update() & layout(),
        // avoiding double-delta AppKit autoresizing distortion when NSPanel or SwiftUI resizes the view.
        glassView.translatesAutoresizingMaskIntoConstraints = true
        glassView.autoresizingMask = []
        glassView.configure(
            cornerRadius: 18,
            tintPreset: liquidAppearance.tintPreset
        )
        addSubview(glassView)

        stageView.wantsLayer = true
        stageView.layer?.backgroundColor = NSColor.clear.cgColor
        stageView.autoresizingMask = []
        glassView.contentView.addSubview(stageView)

        hoverPillLayer.cornerCurve = .continuous
        hoverPillLayer.opacity = 0
        stageView.layer?.addSublayer(hoverPillLayer)

        highlightPillLayer.cornerCurve = .continuous
        highlightPillLayer.opacity = 0
        stageView.layer?.addSublayer(highlightPillLayer)

        foregroundView.wantsLayer = true
        foregroundView.layer?.backgroundColor = NSColor.clear.cgColor
        foregroundView.autoresizingMask = []
        stageView.addSubview(foregroundView)
    }

    public override var intrinsicContentSize: NSSize {
        currentLayout?.panelSize ?? NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    public override func layout() {
        super.layout()
        let targetSize = (bounds.width > 0 && bounds.height > 0)
            ? bounds.size
            : (currentLayout?.panelSize ?? .zero)
        let rect = CGRect(origin: .zero, size: targetSize)
        if glassView.frame != rect {
            glassView.frame = rect
        }
        if stageView.frame != rect {
            stageView.frame = rect
        }
        if foregroundView.frame != rect {
            foregroundView.frame = rect
        }
    }

    /// Pure measurement helper (side-effect-free) for SwiftUI `sizeThatFits` or pre-layout queries.
    public func measureSize(for snapshot: CompositionSnapshot, appearance: LiquidAppearance) -> CGSize {
        computeLayout(for: snapshot, appearance: appearance).layout.panelSize
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyHighlightPalette()
        foregroundView.needsDisplay = true
    }

    /// Recompute layout & update glass geometry + spring highlight for a new snapshot & appearance.
    /// Returns the exact desired panel size in points.
    @discardableResult
    public func update(
        snapshot: CompositionSnapshot,
        appearance: LiquidAppearance,
        animated: Bool = true
    ) -> CGSize {
        let previousCount = self.snapshot.page?.candidates.count ?? 0
        let previousSize = self.currentLayout?.panelSize
        let layoutModeChanged = self.liquidAppearance.layoutMode != appearance.layoutMode
        let hadHighlight = highlightPillLayer.opacity > 0.01

        self.snapshot = snapshot
        self.liquidAppearance = appearance

        let (layout, fonts) = computeLayout(for: snapshot, appearance: appearance)
        self.currentLayout = layout

        if previousSize != layout.panelSize {
            invalidateIntrinsicContentSize()
        }

        // Size views synchronously so zero-latency rendering happens on the very same frame
        let newBounds = CGRect(origin: .zero, size: layout.panelSize)
        glassView.frame = newBounds
        glassView.configure(
            cornerRadius: layout.outerCornerRadius,
            tintPreset: liquidAppearance.tintPreset
        )
        stageView.frame = newBounds
        foregroundView.frame = newBounds

        applyHighlightPalette()

        let page = snapshot.page
        let highlightedIdx = page?.highlightedIndex ?? 0
        let shouldAnimatePill = animated
            && appearance.animateHighlight
            && hadHighlight
            && previousCount > 0
            && !layoutModeChanged

        if let targetItem = layout.items.first(where: { $0.index == highlightedIdx }) ?? layout.items.first {
            updateHighlightPill(to: targetItem.frame, radius: layout.highlightCornerRadius, animated: shouldAnimatePill)
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            highlightPillLayer.opacity = 0
            CATransaction.commit()
        }

        // Always clear stale hover pill & paging hover state across layout/page changes;
        // CandidatePanelController.show() immediately re-syncs against the live cursor after framing.
        clearHoverState()

        foregroundView.configure(
            snapshot: snapshot,
            layout: layout,
            appearance: appearance,
            fonts: fonts,
            highlightedIndex: highlightedIdx,
            hoveredPrev: hoveredPaging == .prev,
            hoveredNext: hoveredPaging == .next
        )

        return layout.panelSize
    }

    private func computeLayout(
        for snapshot: CompositionSnapshot,
        appearance: LiquidAppearance
    ) -> (layout: LiquidGeometry.PanelLayout, fonts: PanelFonts) {
        let fonts = makeFonts(for: appearance)
        let page = snapshot.page
        let candidates = page?.candidates ?? []

        let measured: [LiquidGeometry.MeasuredCandidate] = candidates.map { cand in
            let labelSize = measureText(cand.label, font: fonts.label)
            let textSize = measureText(cand.text, font: fonts.candidate)
            let commentSize = cand.comment.map { measureText($0, font: fonts.comment) } ?? .zero
            return LiquidGeometry.MeasuredCandidate(
                index: cand.index,
                labelSize: labelSize,
                textSize: textSize,
                commentSize: commentSize
            )
        }

        let preeditSize: CGSize?
        if !appearance.showInlinePreedit, let preedit = snapshot.preedit, !preedit.isEmpty {
            preeditSize = measureText(preedit.text, font: fonts.preedit)
        } else {
            preeditSize = nil
        }

        let layout = LiquidGeometry.computeLayout(
            candidates: measured,
            preeditSize: preeditSize,
            hasPreviousPage: page?.hasPreviousPage ?? false,
            hasNextPage: page?.hasNextPage ?? false,
            appearance: appearance
        )
        return (layout, fonts)
    }

    private func updateHighlightPill(to rect: CGRect, radius: CGFloat, animated: Bool) {
        let targetPos = CGPoint(x: rect.midX, y: rect.midY)
        let targetBounds = CGRect(origin: .zero, size: rect.size)

        if animated {
            let currentPos = highlightPillLayer.presentation()?.position ?? highlightPillLayer.position
            let currentBounds = highlightPillLayer.presentation()?.bounds ?? highlightPillLayer.bounds

            let posAnim = CASpringAnimation(keyPath: "position")
            posAnim.mass = 0.72
            posAnim.stiffness = 520
            posAnim.damping = 34
            posAnim.fromValue = NSValue(point: currentPos)
            posAnim.toValue = NSValue(point: targetPos)
            posAnim.duration = posAnim.settlingDuration

            let boundsAnim = CASpringAnimation(keyPath: "bounds")
            boundsAnim.mass = 0.72
            boundsAnim.stiffness = 520
            boundsAnim.damping = 34
            boundsAnim.fromValue = NSValue(rect: currentBounds)
            boundsAnim.toValue = NSValue(rect: targetBounds)
            boundsAnim.duration = boundsAnim.settlingDuration

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            highlightPillLayer.position = targetPos
            highlightPillLayer.bounds = targetBounds
            highlightPillLayer.cornerRadius = radius
            highlightPillLayer.opacity = 1
            CATransaction.commit()

            highlightPillLayer.add(posAnim, forKey: "liquid.pill.position")
            highlightPillLayer.add(boundsAnim, forKey: "liquid.pill.bounds")
        } else {
            highlightPillLayer.removeAllAnimations()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            highlightPillLayer.position = targetPos
            highlightPillLayer.bounds = targetBounds
            highlightPillLayer.cornerRadius = radius
            highlightPillLayer.opacity = 1
            CATransaction.commit()
        }
    }

    private func updateHoverPill(to rect: CGRect?, radius: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let rect {
            hoverPillLayer.frame = rect
            hoverPillLayer.cornerRadius = radius
            hoverPillLayer.opacity = 1
        } else {
            hoverPillLayer.opacity = 0
        }
        CATransaction.commit()
    }

    private func applyHighlightPalette() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua

        effectiveAppearance.performAsCurrentDrawingAppearance {
            switch liquidAppearance.highlightStyle {
            case .frostedLens:
                highlightPillLayer.borderWidth = 0
                highlightPillLayer.borderColor = nil
                if isDark {
                    highlightPillLayer.backgroundColor = NSColor(white: 1.0, alpha: 0.16).cgColor
                } else {
                    highlightPillLayer.backgroundColor = NSColor(white: 0.0, alpha: 0.085).cgColor
                }
            case .systemAccent:
                highlightPillLayer.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(isDark ? 0.88 : 0.92).cgColor
                highlightPillLayer.borderWidth = 0.5
                highlightPillLayer.borderColor = NSColor(white: 1.0, alpha: isDark ? 0.24 : 0.30).cgColor
            case .warmAmber:
                let amber = isDark
                    ? NSColor(srgbRed: 0.89, green: 0.63, blue: 0.24, alpha: 0.90)
                    : NSColor(srgbRed: 0.78, green: 0.47, blue: 0.12, alpha: 0.92)
                highlightPillLayer.backgroundColor = amber.cgColor
                highlightPillLayer.borderWidth = 0.5
                highlightPillLayer.borderColor = NSColor(white: 1.0, alpha: 0.28).cgColor
            }

            hoverPillLayer.backgroundColor = (isDark
                ? NSColor(white: 1.0, alpha: 0.07)
                : NSColor(white: 0.0, alpha: 0.045)
            ).cgColor
        }
    }

    // MARK: - Mouse & Scroll Interaction

    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return bounds.contains(local) ? self : nil
    }

    public override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        handleMouseMoved(at: pt)
    }

    internal func handleMouseMoved(at pt: CGPoint) {
        guard let layout = currentLayout else { return }
        let highlightedIdx = snapshot.page?.highlightedIndex

        if let prev = layout.prevPageRect, prev.contains(pt), snapshot.page?.hasPreviousPage == true {
            hoveredCandidateIndex = nil
            hoveredPaging = .prev
            updateHoverPill(to: prev, radius: prev.height / 2.0)
            foregroundView.setPagingHover(prev: true, next: false)
            return
        }
        if let next = layout.nextPageRect, next.contains(pt), snapshot.page?.hasNextPage == true {
            hoveredCandidateIndex = nil
            hoveredPaging = .next
            updateHoverPill(to: next, radius: next.height / 2.0)
            foregroundView.setPagingHover(prev: false, next: true)
            return
        }

        if hoveredPaging != .none {
            hoveredPaging = .none
            foregroundView.setPagingHover(prev: false, next: false)
            updateHoverPill(to: nil, radius: layout.highlightCornerRadius)
        }

        if let hit = layout.items.first(where: { $0.frame.contains(pt) }) {
            let changed = hoveredCandidateIndex != hit.index
            hoveredCandidateIndex = hit.index
            if hit.index != highlightedIdx {
                updateHoverPill(to: hit.frame, radius: layout.highlightCornerRadius)
            } else {
                updateHoverPill(to: nil, radius: layout.highlightCornerRadius)
            }
            if changed {
                interactionDelegate?.candidatePanelDidHover(index: hit.index)
            }
        } else if hoveredCandidateIndex != nil {
            hoveredCandidateIndex = nil
            updateHoverPill(to: nil, radius: layout.highlightCornerRadius)
        }
    }

    public override func mouseExited(with event: NSEvent) {
        clearHoverState()
    }

    internal func clearHoverState() {
        hoveredCandidateIndex = nil
        hoveredPaging = .none
        updateHoverPill(to: nil, radius: 8)
        foregroundView.setPagingHover(prev: false, next: false)
    }

    /// Re-evaluates hover highlight against the live screen cursor after the panel resizes or moves.
    internal func syncHoverToCurrentCursor() {
        guard let window else {
            clearHoverState()
            return
        }
        let winPt = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        let localPt = convert(winPt, from: nil)
        if bounds.contains(localPt) {
            handleMouseMoved(at: localPt)
        } else {
            clearHoverState()
        }
    }

    internal var debugHoverPillOpacity: Float {
        hoverPillLayer.opacity
    }

    internal var debugHoverPillFrame: CGRect {
        hoverPillLayer.frame
    }

    public override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        handleClick(at: pt)
    }

    internal func handleClick(at pt: CGPoint) {
        guard let layout = currentLayout else { return }

        if let prev = layout.prevPageRect, prev.contains(pt), snapshot.page?.hasPreviousPage == true {
            interactionDelegate?.candidatePanelDidRequestPageChange(backward: true)
            return
        }
        if let next = layout.nextPageRect, next.contains(pt), snapshot.page?.hasNextPage == true {
            interactionDelegate?.candidatePanelDidRequestPageChange(backward: false)
            return
        }
        if let hit = layout.items.first(where: { $0.frame.contains(pt) }) {
            interactionDelegate?.candidatePanelDidSelect(index: hit.index)
        }
    }

    internal var debugCurrentLayout: LiquidGeometry.PanelLayout? {
        currentLayout
    }

    public override func scrollWheel(with event: NSEvent) {
        handleScrollWheel(event)
    }

    internal func handleScrollWheel(_ event: NSEvent) {
        let delta = abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX)
            ? event.scrollingDeltaY
            : event.scrollingDeltaX
        guard abs(delta) > 2.5 else { return }
        interactionDelegate?.candidatePanelDidRequestPageChange(backward: delta > 0)
    }

    // MARK: - Typography Helpers

    fileprivate struct PanelFonts {
        let label: NSFont
        let candidate: NSFont
        let candidateSelected: NSFont
        let comment: NSFont
        let preedit: NSFont
        let chevron: NSFont
    }

    private func makeFonts(for appearance: LiquidAppearance) -> PanelFonts {
        let size = appearance.fontSize
        return PanelFonts(
            label: NSFont.monospacedDigitSystemFont(ofSize: max(11.0, size * 0.76), weight: .medium),
            candidate: NSFont.systemFont(ofSize: size, weight: .regular),
            candidateSelected: NSFont.systemFont(ofSize: size, weight: .medium),
            comment: NSFont.systemFont(ofSize: max(11.0, size * 0.78), weight: .regular),
            preedit: NSFont.systemFont(ofSize: max(12.5, size * 0.86), weight: .regular),
            chevron: NSFont.systemFont(ofSize: max(11.5, size * 0.80), weight: .medium)
        )
    }

    private func measureText(_ text: String, font: NSFont) -> CGSize {
        let size = (text as NSString).size(withAttributes: [.font: font])
        return CGSize(width: ceil(size.width), height: ceil(size.height))
    }
}

/// Crisp vector-text foreground view rendered inside `NSGlassEffectView.contentView` above the spring pill.
@MainActor
private final class CandidateForegroundView: NSView {
    private var snapshot: CompositionSnapshot = .empty
    private var layout: LiquidGeometry.PanelLayout?
    private var liquidAppearance: LiquidAppearance = .default
    private var fonts: CandidatePanelView.PanelFonts?
    private var highlightedIndex: Int = 0
    private var hoveredPrev: Bool = false
    private var hoveredNext: Bool = false

    func configure(
        snapshot: CompositionSnapshot,
        layout: LiquidGeometry.PanelLayout,
        appearance: LiquidAppearance,
        fonts: CandidatePanelView.PanelFonts,
        highlightedIndex: Int,
        hoveredPrev: Bool,
        hoveredNext: Bool
    ) {
        self.snapshot = snapshot
        self.layout = layout
        self.liquidAppearance = appearance
        self.fonts = fonts
        self.highlightedIndex = highlightedIndex
        self.hoveredPrev = hoveredPrev
        self.hoveredNext = hoveredNext
        self.needsDisplay = true
    }

    func setPagingHover(prev: Bool, next: Bool) {
        if hoveredPrev != prev || hoveredNext != next {
            hoveredPrev = prev
            hoveredNext = next
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let layout, let fonts else { return }
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua

        // Paint a visually imperceptible 1% alpha fill strictly inside the capsule path so macOS
        // WindowServer includes the entire capsule interior (including the 24x24pt paging hit
        // targets) in the clickable window shape while keeping the 24pt shadow margin click-through.
        NSColor(white: isDark ? 0.0 : 1.0, alpha: 0.01).setFill()
        NSBezierPath(
            roundedRect: bounds,
            xRadius: layout.outerCornerRadius,
            yRadius: layout.outerCornerRadius
        ).fill()

        // Draw optional preedit bar + whisper hairline divider
        if let preeditFrame = layout.preeditFrame, let preedit = snapshot.preedit, !preedit.isEmpty {
            let preeditAttr = NSMutableAttributedString(
                string: preedit.text,
                attributes: [
                    .font: fonts.preedit,
                    .foregroundColor: NSColor.secondaryLabelColor,
                ]
            )
            if !preedit.selectionRange.isEmpty {
                let nsRange = NSRange(location: preedit.selectionRange.lowerBound, length: preedit.selectionRange.count)
                if NSMaxRange(nsRange) <= preeditAttr.length {
                    preeditAttr.addAttribute(.foregroundColor, value: NSColor.labelColor, range: nsRange)
                }
            }
            preeditAttr.draw(at: preeditFrame.origin)

            if let divY = layout.dividerY {
                let dividerColor = isDark
                    ? NSColor(white: 1.0, alpha: 0.11)
                    : NSColor(white: 0.0, alpha: 0.08)
                dividerColor.setFill()
                NSRect(x: 10, y: divY, width: bounds.width - 20, height: 0.5).fill()
            }
        }

        // Draw candidates
        guard let page = snapshot.page else { return }
        let usesSolidColoredPill = liquidAppearance.highlightStyle == .systemAccent || liquidAppearance.highlightStyle == .warmAmber

        for item in layout.items {
            guard item.index < page.candidates.count else { continue }
            let cand = page.candidates[item.index]
            let isSelected = item.index == highlightedIndex

            let textColor: NSColor
            let labelColor: NSColor
            let commentColor: NSColor

            if isSelected && usesSolidColoredPill {
                let onPill: NSColor = (liquidAppearance.highlightStyle == .warmAmber && isDark)
                    ? NSColor(srgbRed: 0.09, green: 0.09, blue: 0.11, alpha: 1.0)
                    : NSColor.white
                textColor = onPill
                labelColor = onPill.withAlphaComponent(0.76)
                commentColor = onPill.withAlphaComponent(0.78)
            } else if isSelected {
                textColor = NSColor.labelColor
                labelColor = NSColor.labelColor.withAlphaComponent(0.68)
                commentColor = NSColor.secondaryLabelColor
            } else {
                textColor = NSColor.labelColor.withAlphaComponent(0.92)
                labelColor = NSColor.secondaryLabelColor.withAlphaComponent(isDark ? 0.82 : 0.78)
                commentColor = NSColor.secondaryLabelColor.withAlphaComponent(0.85)
            }

            (cand.label as NSString).draw(
                at: item.labelOrigin,
                withAttributes: [
                    .font: fonts.label,
                    .foregroundColor: labelColor,
                ]
            )

            (cand.text as NSString).draw(
                at: item.textOrigin,
                withAttributes: [
                    .font: isSelected ? fonts.candidateSelected : fonts.candidate,
                    .foregroundColor: textColor,
                ]
            )

            if let comment = cand.comment, let commentOrigin = item.commentOrigin {
                (comment as NSString).draw(
                    at: commentOrigin,
                    withAttributes: [
                        .font: fonts.comment,
                        .foregroundColor: commentColor,
                    ]
                )
            }
        }

        // Draw subtle vertical hairline separating candidates from paging controls
        if let divRect = layout.pagingDividerRect {
            let divColor = isDark
                ? NSColor(white: 1.0, alpha: 0.14)
                : NSColor(white: 0.0, alpha: 0.10)
            divColor.setFill()
            divRect.fill()
        }

        // Draw crisp vector paging chevrons (explicit labelColor alphas prevent tertiaryLabelColor.withAlphaComponent inversion)
        let enabledChevron = NSColor.labelColor.withAlphaComponent(isDark ? 0.78 : 0.74)
        let disabledChevron = NSColor.labelColor.withAlphaComponent(isDark ? 0.22 : 0.18)

        if let prevRect = layout.prevPageRect {
            let color = page.hasPreviousPage
                ? (hoveredPrev ? NSColor.labelColor : enabledChevron)
                : disabledChevron
            drawVectorChevron(pointingLeft: true, in: prevRect, color: color)
        }
        if let nextRect = layout.nextPageRect {
            let color = page.hasNextPage
                ? (hoveredNext ? NSColor.labelColor : enabledChevron)
                : disabledChevron
            drawVectorChevron(pointingLeft: false, in: nextRect, color: color)
        }
    }

    private func drawVectorChevron(pointingLeft: Bool, in rect: CGRect, color: NSColor) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let halfW: CGFloat = 2.1
        let halfH: CGFloat = 4.2
        // Subtle optical nudge so the triangle's visual center aligns with the circular button center
        let cx = rect.midX + (pointingLeft ? -0.35 : 0.35)
        let cy = rect.midY

        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(1.5)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        if pointingLeft {
            ctx.move(to: CGPoint(x: cx + halfW, y: cy + halfH))
            ctx.addLine(to: CGPoint(x: cx - halfW, y: cy))
            ctx.addLine(to: CGPoint(x: cx + halfW, y: cy - halfH))
        } else {
            ctx.move(to: CGPoint(x: cx - halfW, y: cy + halfH))
            ctx.addLine(to: CGPoint(x: cx + halfW, y: cy))
            ctx.addLine(to: CGPoint(x: cx - halfW, y: cy - halfH))
        }
        ctx.strokePath()
        ctx.restoreGState()
    }
}
