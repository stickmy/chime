import AppKit
import QuartzCore

/// Always-active macOS Liquid Glass optical surface engineered specifically for non-activating
/// floating IME panels (100% public AppKit APIs).
///
/// Optical craftsmanship notes:
/// - Always-active `NSVisualEffectView(state: .active)` avoids macOS 26/27 `NSGlassEffectView`
///   degrading into an inactive opaque gray slab inside a `.nonactivatingPanel`.
/// - Automatically honors macOS System Settings -> Accessibility -> Reduce Transparency &
///   Increase Contrast in real time without restarting the IME.
/// - Single razor-thin 0.5pt specular edge (no stacked multi-band rings) paired with an
///   even-odd punched-out dual-stage floating shadow strictly outside the capsule.
@MainActor
public final class LiquidGlassSurfaceView: NSView {
    /// Transparent margin around the capsule inside an `NSPanel` so floating shadows never clip.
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
    private let innerRimGradient = CAGradientLayer()
    private let innerRimMask = CAShapeLayer()
    private let outerHairlineLayer = CAShapeLayer()

    private var currentCornerRadius: CGFloat = 18.0
    private var currentTintPreset: GlassTintPreset = .adaptive
    private var cachedMaskKey: MaskCacheKey?
    private var accessibilityObserver: NSObjectProtocol?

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

    isolated deinit {
        if let observer = accessibilityObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    private func setupHierarchy(blendingMode: NSVisualEffectView.BlendingMode) {
        wantsLayer = true
        clipsToBounds = false
        layer?.masksToBounds = false
        layer?.backgroundColor = NSColor.clear.cgColor

        // 1. Even-odd punched-out floating shadow (strictly OUTSIDE the capsule so glass stays pure)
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

        // 2. Always-active crystalline translucent backdrop blur
        backdropView.translatesAutoresizingMaskIntoConstraints = true
        backdropView.autoresizingMask = []
        backdropView.blendingMode = blendingMode
        backdropView.state = .active
        backdropView.material = .hudWindow
        backdropView.wantsLayer = true
        backdropView.layer?.cornerCurve = .continuous
        backdropView.layer?.masksToBounds = true
        addSubview(backdropView)

        // 3. Clean optical coat (minimal glaze + optional tint + single 0.5pt directional specular hairline)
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

        // Single crisp 0.5pt specular edge — avoids multi-band halo stacking
        innerRimGradient.startPoint = CGPoint(x: 0.25, y: 1.0)
        innerRimGradient.endPoint = CGPoint(x: 0.75, y: 0.0)
        innerRimMask.fillColor = nil
        innerRimMask.strokeColor = NSColor.white.cgColor
        innerRimMask.lineWidth = 0.5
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

        accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.applyPalette()
            }
        }

        applyPalette()
    }

    public func configure(
        cornerRadius: CGFloat,
        tintPreset: GlassTintPreset
    ) {
        currentCornerRadius = cornerRadius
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

        // Shadow host + even-odd cutout mask strictly outside capsule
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

        // Single 0.5pt directional specular edge (inset 0.5pt inside outer hairline)
        innerRimGradient.frame = rect
        innerRimMask.frame = rect
        let innerRect = rect.insetBy(dx: 0.5, dy: 0.5)
        let innerR = max(0, clampedRadius - 0.5)
        innerRimMask.path = CGPath(roundedRect: innerRect, cornerWidth: innerR, cornerHeight: innerR, transform: nil)

        // Crisp 0.5pt outer definition hairline (Light mode / Increase Contrast)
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
        let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        let increaseContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast

        // Single finely calibrated always-active crystalline glass:
        // - Light mode uses `.hudWindow` @ 0.80 + crisp 0.14 white glaze (airy translucency while
        //   keeping black text comfortable even when floating over dark apps).
        // - Dark mode uses `.hudWindow` @ 0.86 + smoked obsidian glaze so white text stays crisp
        //   even when floating over bright white apps (never washes out into pale chalky gray).
        backdropView.state = .active
        backdropView.material = .hudWindow
        backdropView.alphaValue = reduceTransparency ? 0.0 : (isDark ? 0.86 : 0.80)

        effectiveAppearance.performAsCurrentDrawingAppearance {
            CATransaction.begin()
            CATransaction.setDisableActions(true)

            // 1. Optical glaze (or crisp solid card when Reduce Transparency is enabled)
            let baseGlaze: NSColor
            if reduceTransparency {
                baseGlaze = isDark
                    ? NSColor(srgbRed: 0.14, green: 0.145, blue: 0.16, alpha: 0.98)
                    : NSColor(srgbRed: 0.965, green: 0.965, blue: 0.972, alpha: 0.98)
            } else if isDark {
                baseGlaze = NSColor(srgbRed: 0.075, green: 0.08, blue: 0.10, alpha: 0.46)
            } else {
                baseGlaze = NSColor(white: 1.0, alpha: 0.20)
            }
            opticalOverlayLayer.backgroundColor = baseGlaze.cgColor

            if let tint = currentTintPreset.tintColor {
                tintLayer.backgroundColor = tint.withAlphaComponent(reduceTransparency ? 0.14 : 0.10).cgColor
            } else {
                tintLayer.backgroundColor = NSColor.clear.cgColor
            }

            // 2. Single ultra-clean 0.5pt directional edge (zero multi-layer border stacking)
            if isDark {
                let topAlpha: CGFloat = increaseContrast ? 0.44 : 0.28
                innerRimGradient.colors = [
                    NSColor(white: 1.0, alpha: topAlpha).cgColor,
                    NSColor(white: 1.0, alpha: increaseContrast ? 0.20 : 0.10).cgColor,
                    NSColor(white: 1.0, alpha: increaseContrast ? 0.28 : 0.16).cgColor,
                ]
                outerHairlineLayer.strokeColor = NSColor(white: 0.0, alpha: increaseContrast ? 0.55 : 0.22).cgColor
            } else {
                innerRimGradient.colors = [
                    NSColor(white: 1.0, alpha: reduceTransparency ? 0.35 : 0.52).cgColor,
                    NSColor(white: 1.0, alpha: 0.14).cgColor,
                    NSColor(white: 1.0, alpha: reduceTransparency ? 0.20 : 0.30).cgColor,
                ]
                outerHairlineLayer.strokeColor = NSColor(white: 0.0, alpha: increaseContrast ? 0.26 : 0.09).cgColor
            }
            innerRimGradient.locations = [0.0, 0.50, 1.0]

            // 3. Dual-stage physical elevation shadow (strictly outside capsule via evenOdd cutout)
            ambientShadowLayer.shadowColor = NSColor.black.cgColor
            ambientShadowLayer.shadowOpacity = isDark ? 0.32 : 0.15
            ambientShadowLayer.shadowRadius = isDark ? 16.0 : 14.0
            ambientShadowLayer.shadowOffset = CGSize(width: 0, height: -5)

            contactShadowLayer.shadowColor = NSColor.black.cgColor
            contactShadowLayer.shadowOpacity = isDark ? 0.18 : 0.08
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
