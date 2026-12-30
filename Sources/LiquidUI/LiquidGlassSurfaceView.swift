import AppKit
import QuartzCore

/// Always-active macOS Liquid Glass optical surface built purely on public AppKit APIs.
///
/// Why this exists instead of relying on bare `NSGlassEffectView` inside an IME `NSPanel`:
/// - `NSGlassEffectView` has no public `state` override and degrades to an opaque, flat gray
///   fill inside a `.nonactivatingPanel` (which must never steal key focus from the user's app).
/// - By composing an always-active `NSVisualEffectView(state: .active)` with an even-odd
///   punched-out dual-stage floating shadow, optical glaze/tint, curved top specular sheen, and
///   a directional inner specular rim, the surface stays luminous and translucent in both live
///   non-activating IME panels and the interactive preview studio.
@MainActor
public final class LiquidGlassSurfaceView: NSView {
    /// Transparent margin required around the surface in an `NSPanel` so floating shadows never clip.
    public static let shadowMargin: CGFloat = 24.0

    // Four explicit NSView layers guarantee deterministic back-to-front z-order in AppKit
    private let shadowHostView = NonInteractiveView()
    private let backdropView = NSVisualEffectView()
    private let opticalOverlayView = NonInteractiveView()
    /// All interactive / foreground content should be placed inside `contentView`.
    public let contentView = NSView()

    private let shadowHostLayer = CALayer()
    private let ambientShadowLayer = CALayer()
    private let contactShadowLayer = CALayer()
    private let shadowCutoutMask = CAShapeLayer()

    private let opticalOverlayLayer = CALayer()
    private let tintLayer = CALayer()
    private let sheenLayer = CAGradientLayer()
    private let innerRimGradient = CAGradientLayer()
    private let innerRimMask = CAShapeLayer()
    private let outerHairlineLayer = CAShapeLayer()

    private var currentCornerRadius: CGFloat = 18.0
    private var currentGlassStyle: GlassMaterialStyle = .regular
    private var currentTintPreset: GlassTintPreset = .adaptive
    private var cachedMaskKey: MaskCacheKey?

    private struct MaskCacheKey: Equatable {
        let width: Int
        let height: Int
        let radiusTenths: Int
    }

    public init(blendingMode: NSVisualEffectView.BlendingMode = .behindWindow) {
        super.init(frame: .zero)
        setupHierarchy(blendingMode: blendingMode)
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupHierarchy(blendingMode: .behindWindow)
    }

    private func setupHierarchy(blendingMode: NSVisualEffectView.BlendingMode) {
        wantsLayer = true
        clipsToBounds = false
        layer?.masksToBounds = false
        layer?.backgroundColor = NSColor.clear.cgColor

        // 1. Even-odd punched-out floating shadow (strictly OUTSIDE the capsule so glass stays clear)
        shadowHostView.wantsLayer = true
        shadowHostView.clipsToBounds = false
        shadowHostView.autoresizingMask = []
        shadowHostView.layer?.masksToBounds = false
        shadowHostView.layer?.backgroundColor = NSColor.clear.cgColor

        shadowHostLayer.masksToBounds = false
        shadowCutoutMask.fillRule = .evenOdd
        shadowHostLayer.mask = shadowCutoutMask

        ambientShadowLayer.masksToBounds = false
        contactShadowLayer.masksToBounds = false
        shadowHostLayer.addSublayer(ambientShadowLayer)
        shadowHostLayer.addSublayer(contactShadowLayer)
        shadowHostView.layer?.addSublayer(shadowHostLayer)
        addSubview(shadowHostView)

        // 2. Always-active live behind/within-window backdrop blur
        backdropView.translatesAutoresizingMaskIntoConstraints = true
        backdropView.autoresizingMask = []
        backdropView.blendingMode = blendingMode
        backdropView.state = .active
        backdropView.material = .hudWindow
        backdropView.wantsLayer = true
        backdropView.layer?.cornerCurve = .continuous
        backdropView.layer?.masksToBounds = true
        addSubview(backdropView)

        // 3. Optical glass coat (glaze + optional tint + specular lens sheen + directional rim)
        opticalOverlayView.wantsLayer = true
        opticalOverlayView.clipsToBounds = false
        opticalOverlayView.autoresizingMask = []
        opticalOverlayView.layer?.masksToBounds = false
        opticalOverlayView.layer?.backgroundColor = NSColor.clear.cgColor

        opticalOverlayLayer.masksToBounds = true
        opticalOverlayLayer.cornerCurve = .continuous
        opticalOverlayView.layer?.addSublayer(opticalOverlayLayer)

        tintLayer.cornerCurve = .continuous
        opticalOverlayLayer.addSublayer(tintLayer)

        sheenLayer.startPoint = CGPoint(x: 0.5, y: 1.0) // AppKit layer coords: top -> bottom
        sheenLayer.endPoint = CGPoint(x: 0.5, y: 0.0)
        opticalOverlayLayer.addSublayer(sheenLayer)

        innerRimGradient.startPoint = CGPoint(x: 0.25, y: 1.0)
        innerRimGradient.endPoint = CGPoint(x: 0.75, y: 0.0)
        innerRimMask.fillColor = nil
        innerRimMask.strokeColor = NSColor.white.cgColor
        innerRimMask.lineWidth = 1.15
        innerRimGradient.mask = innerRimMask
        opticalOverlayLayer.addSublayer(innerRimGradient)

        outerHairlineLayer.fillColor = nil
        outerHairlineLayer.lineWidth = 0.5
        opticalOverlayView.layer?.addSublayer(outerHairlineLayer)
        addSubview(opticalOverlayView)

        // 4. Foreground content container (strictly above optical coat, clipped to capsule)
        contentView.wantsLayer = true
        contentView.autoresizingMask = []
        contentView.layer?.backgroundColor = NSColor.clear.cgColor
        contentView.layer?.cornerCurve = .continuous
        contentView.layer?.masksToBounds = true
        addSubview(contentView)

        applyPalette()
    }

    public func configure(
        cornerRadius: CGFloat,
        glassStyle: GlassMaterialStyle,
        tintPreset: GlassTintPreset
    ) {
        currentCornerRadius = cornerRadius
        currentGlassStyle = glassStyle
        currentTintPreset = tintPreset
        applyPalette()
        syncGeometry()
    }

    public override func layout() {
        super.layout()
        syncGeometry()
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyPalette()
    }

    private func syncGeometry() {
        let rect = bounds
        guard rect.width > 0.5, rect.height > 0.5 else { return }
        let clampedRadius = min(currentCornerRadius, min(rect.width, rect.height) / 2.0)

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        // Shadow host + even-odd cutout mask
        let pad = Self.shadowMargin + 12.0
        let hostRect = rect.insetBy(dx: -pad, dy: -pad)
        if shadowHostView.frame != hostRect {
            shadowHostView.frame = hostRect
        }
        shadowHostLayer.frame = shadowHostView.bounds
        ambientShadowLayer.frame = shadowHostLayer.bounds
        contactShadowLayer.frame = shadowHostLayer.bounds

        let capsuleInHost = CGRect(x: pad, y: pad, width: rect.width, height: rect.height)
        let capsulePath = CGPath(roundedRect: capsuleInHost, cornerWidth: clampedRadius, cornerHeight: clampedRadius, transform: nil)
        ambientShadowLayer.shadowPath = capsulePath
        contactShadowLayer.shadowPath = capsulePath

        let cutout = CGMutablePath()
        cutout.addRect(shadowHostLayer.bounds)
        cutout.addPath(capsulePath)
        shadowCutoutMask.frame = shadowHostLayer.bounds
        shadowCutoutMask.path = cutout

        // Backdrop blur frame + rounded mask
        if backdropView.frame != rect {
            backdropView.frame = rect
        }
        backdropView.layer?.cornerRadius = clampedRadius
        updateBackdropMaskIfNeeded(size: rect.size, radius: clampedRadius)

        // Optical overlay
        if opticalOverlayView.frame != rect {
            opticalOverlayView.frame = rect
        }
        opticalOverlayLayer.frame = rect
        opticalOverlayLayer.cornerRadius = clampedRadius
        tintLayer.frame = rect
        sheenLayer.frame = rect

        // Inner specular rim stroke (inset 0.55pt so full stroke stays crisp inside edge)
        innerRimGradient.frame = rect
        innerRimMask.frame = rect
        let innerRect = rect.insetBy(dx: 0.55, dy: 0.55)
        let innerR = max(0, clampedRadius - 0.55)
        innerRimMask.path = CGPath(roundedRect: innerRect, cornerWidth: innerR, cornerHeight: innerR, transform: nil)

        // Crisp 0.5pt outer definition hairline
        outerHairlineLayer.frame = rect
        let outerRect = rect.insetBy(dx: 0.25, dy: 0.25)
        let outerR = max(0, clampedRadius - 0.25)
        outerHairlineLayer.path = CGPath(roundedRect: outerRect, cornerWidth: outerR, cornerHeight: outerR, transform: nil)

        // Foreground content container
        if contentView.frame != rect {
            contentView.frame = rect
        }
        contentView.layer?.cornerRadius = clampedRadius

        CATransaction.commit()
    }

    private func updateBackdropMaskIfNeeded(size: CGSize, radius: CGFloat) {
        let key = MaskCacheKey(
            width: Int(ceil(size.width * 2)),
            height: Int(ceil(size.height * 2)),
            radiusTenths: Int(round(radius * 10))
        )
        guard key != cachedMaskKey else { return }
        cachedMaskKey = key

        let image = NSImage(size: size, flipped: false) { drawRect in
            NSColor.black.setFill()
            let path = NSBezierPath(roundedRect: drawRect, xRadius: radius, yRadius: radius)
            path.fill()
            return true
        }
        image.isTemplate = false
        backdropView.maskImage = image
    }

    private func applyPalette() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let isClear = currentGlassStyle == .clear

        // Always-active visual effect material tuned for maximum optical translucency
        backdropView.state = .active
        if isClear {
            backdropView.material = .hudWindow
        } else {
            backdropView.material = isDark ? .hudWindow : .popover
        }

        effectiveAppearance.performAsCurrentDrawingAppearance {
            CATransaction.begin()
            CATransaction.setDisableActions(true)

            // 1. Subtle glass glaze + user tint preset
            let baseGlaze: NSColor
            if isDark {
                baseGlaze = NSColor(white: 1.0, alpha: isClear ? 0.025 : 0.065)
            } else {
                baseGlaze = NSColor(white: 1.0, alpha: isClear ? 0.08 : 0.22)
            }

            if let tint = currentTintPreset.tintColor {
                opticalOverlayLayer.backgroundColor = baseGlaze.cgColor
                tintLayer.backgroundColor = tint.withAlphaComponent(isClear ? 0.10 : 0.14).cgColor
            } else {
                opticalOverlayLayer.backgroundColor = baseGlaze.cgColor
                tintLayer.backgroundColor = NSColor.clear.cgColor
            }

            // 2. Curved top-to-bottom specular light reflection (lens curvature highlight)
            if isDark {
                sheenLayer.colors = [
                    NSColor(white: 1.0, alpha: isClear ? 0.15 : 0.19).cgColor,
                    NSColor(white: 1.0, alpha: 0.035).cgColor,
                    NSColor(white: 1.0, alpha: 0.0).cgColor,
                    NSColor(white: 1.0, alpha: 0.055).cgColor,
                ]
            } else {
                sheenLayer.colors = [
                    NSColor(white: 1.0, alpha: isClear ? 0.48 : 0.56).cgColor,
                    NSColor(white: 1.0, alpha: 0.10).cgColor,
                    NSColor(white: 1.0, alpha: 0.0).cgColor,
                    NSColor(white: 1.0, alpha: 0.14).cgColor,
                ]
            }
            sheenLayer.locations = [0.0, 0.36, 0.72, 1.0]

            // 3. Directional Liquid Glass specular inner rim (bright upper edge + subtle lower bounce)
            if isDark {
                innerRimGradient.colors = [
                    NSColor(white: 1.0, alpha: isClear ? 0.48 : 0.40).cgColor,
                    NSColor(white: 1.0, alpha: 0.13).cgColor,
                    NSColor(white: 1.0, alpha: 0.26).cgColor,
                ]
                outerHairlineLayer.strokeColor = NSColor(white: 0.0, alpha: 0.44).cgColor
            } else {
                innerRimGradient.colors = [
                    NSColor(white: 1.0, alpha: isClear ? 0.96 : 0.90).cgColor,
                    NSColor(white: 1.0, alpha: 0.40).cgColor,
                    NSColor(white: 1.0, alpha: 0.68).cgColor,
                ]
                outerHairlineLayer.strokeColor = NSColor(white: 0.0, alpha: 0.12).cgColor
            }
            innerRimGradient.locations = [0.0, 0.52, 1.0]

            // 4. Dual-stage physical elevation shadow (never clipped, never muddies glass interior)
            ambientShadowLayer.shadowColor = NSColor.black.cgColor
            ambientShadowLayer.shadowOpacity = isDark ? 0.46 : 0.16
            ambientShadowLayer.shadowRadius = isDark ? 18.0 : 15.0
            ambientShadowLayer.shadowOffset = CGSize(width: 0, height: -6)

            contactShadowLayer.shadowColor = NSColor.black.cgColor
            contactShadowLayer.shadowOpacity = isDark ? 0.28 : 0.09
            contactShadowLayer.shadowRadius = 3.5
            contactShadowLayer.shadowOffset = CGSize(width: 0, height: -1.5)

            CATransaction.commit()
        }
    }
}

/// Transparent helper view that never intercepts mouse events.
@MainActor
private final class NonInteractiveView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}
