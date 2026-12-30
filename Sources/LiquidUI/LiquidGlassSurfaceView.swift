import AppKit
import QuartzCore

/// Native macOS 26+ Liquid Glass optical surface backed directly by Apple's GPU `NSGlassEffectView`.
///
/// Design highlights:
/// - Uses genuine `NSGlassEffectView` (`.regular` / `.clear`, plus macOS 27+ `effectIsInteractive`)
///   so WindowServer performs true real-time edge refraction, lensing distortion, and specular rim
///   lighting — never downgraded to legacy flat Gaussian frost.
/// - Pairs `NSGlassEffectView` with an even-odd punched-out floating elevation shadow rendered
///   strictly *outside* the glass capsule into the `NSPanel`'s transparent `shadowMargin` canvas,
///   ensuring crisp physical depth even over pure white backgrounds without muddying the glass.
@MainActor
public final class LiquidGlassSurfaceView: NSView {
    /// Transparent margin around the capsule inside an `NSPanel` so shadows & glass bloom never clip.
    public static let shadowMargin: CGFloat = 24.0

    private let shadowHostView = NonInteractiveView()
    private let glassView = NSGlassEffectView()
    /// All foreground content lives inside `glassView.contentView` per Apple's SDK contract.
    public let contentView = NSView()

    private let shadowHostLayer = CALayer()
    private let ambientShadowLayer = CALayer()
    private let contactShadowLayer = CALayer()
    private let shadowCutoutMask = CAShapeLayer()

    private var currentCornerRadius: CGFloat = 18.0
    private var currentGlassStyle: GlassMaterialStyle = .regular
    private var currentTintPreset: GlassTintPreset = .adaptive

    public override init(frame frameRect: NSRect = .zero) {
        super.init(frame: frameRect)
        setupHierarchy()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupHierarchy()
    }

    private func setupHierarchy() {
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

        // 2. Genuine macOS 26+ NSGlassEffectView (real WindowServer GPU refraction & lensing)
        glassView.translatesAutoresizingMaskIntoConstraints = true
        glassView.autoresizingMask = []
        glassView.style = currentGlassStyle.nsGlassStyle
        glassView.tintColor = currentTintPreset.tintColor
        if #available(macOS 27.0, *) {
            glassView.effectIsInteractive = true
        }
        addSubview(glassView)

        // 3. Foreground content strictly hosted inside glassView.contentView
        contentView.wantsLayer = true
        contentView.autoresizingMask = []
        contentView.layer?.backgroundColor = NSColor.clear.cgColor
        glassView.contentView = contentView

        applyShadowPalette()
    }

    public func configure(
        cornerRadius: CGFloat,
        glassStyle: GlassMaterialStyle,
        tintPreset: GlassTintPreset
    ) {
        currentCornerRadius = cornerRadius
        currentGlassStyle = glassStyle
        currentTintPreset = tintPreset

        glassView.style = glassStyle.nsGlassStyle
        glassView.tintColor = tintPreset.tintColor
        applyShadowPalette()
        syncGeometry()
    }

    public override func layout() {
        super.layout()
        syncGeometry()
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyShadowPalette()
    }

    private func syncGeometry() {
        let rect = bounds
        guard rect.width > 0.5, rect.height > 0.5 else { return }
        let clampedRadius = min(currentCornerRadius, min(rect.width, rect.height) / 2.0)

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        // Shadow host + even-odd cutout mask strictly outside the capsule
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

        // Native NSGlassEffectView + contentView
        if glassView.frame != rect {
            glassView.frame = rect
        }
        glassView.cornerRadius = clampedRadius
        if contentView.frame != rect {
            contentView.frame = rect
        }

        CATransaction.commit()
    }

    private func applyShadowPalette() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua

        effectiveAppearance.performAsCurrentDrawingAppearance {
            CATransaction.begin()
            CATransaction.setDisableActions(true)

            ambientShadowLayer.shadowColor = NSColor.black.cgColor
            ambientShadowLayer.shadowOpacity = isDark ? 0.42 : 0.13
            ambientShadowLayer.shadowRadius = isDark ? 18.0 : 14.0
            ambientShadowLayer.shadowOffset = CGSize(width: 0, height: -6)

            contactShadowLayer.shadowColor = NSColor.black.cgColor
            contactShadowLayer.shadowOpacity = isDark ? 0.24 : 0.075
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
