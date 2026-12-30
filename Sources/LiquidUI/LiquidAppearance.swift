import AppKit
import Foundation

/// Layout geometry for the Liquid Glass candidate panel.
public enum CandidateLayoutMode: String, Codable, CaseIterable, Sendable {
    /// Signature Tahoe single-row concentric Liquid Glass capsule.
    case horizontalCapsule
    /// Refined floating vertical glass card with full-width rows.
    case verticalCard

    public var displayName: String {
        switch self {
        case .horizontalCapsule: return "横向胶囊"
        case .verticalCard: return "竖排卡片"
        }
    }
}

/// Native macOS 26 `NSGlassEffectView.Style` selector.
public enum GlassMaterialStyle: String, Codable, CaseIterable, Sendable {
    case regular
    case clear

    public var displayName: String {
        switch self {
        case .regular: return "标准液态玻璃 (Regular)"
        case .clear: return "高透液态玻璃 (Clear)"
        }
    }

    public var nsGlassStyle: NSGlassEffectView.Style {
        switch self {
        case .regular: return .regular
        case .clear: return .clear
        }
    }
}

/// Subtle optical tint preset applied to `NSGlassEffectView.tintColor`.
public enum GlassTintPreset: String, Codable, CaseIterable, Sendable {
    case adaptive
    case graphite
    case amber
    case ocean
    case sage
    case rose

    public var displayName: String {
        switch self {
        case .adaptive: return "系统自适应"
        case .graphite: return "石墨灰"
        case .amber: return "琥珀暖金"
        case .ocean: return "深海静蓝"
        case .sage: return "鼠尾草绿"
        case .rose: return "暮色柔粉"
        }
    }

    public var tintColor: NSColor? {
        switch self {
        case .adaptive: return nil
        case .graphite: return NSColor(srgbRed: 0.45, green: 0.47, blue: 0.52, alpha: 0.14)
        case .amber:    return NSColor(srgbRed: 0.88, green: 0.62, blue: 0.24, alpha: 0.14)
        case .ocean:    return NSColor(srgbRed: 0.20, green: 0.50, blue: 0.86, alpha: 0.14)
        case .sage:     return NSColor(srgbRed: 0.38, green: 0.64, blue: 0.48, alpha: 0.14)
        case .rose:     return NSColor(srgbRed: 0.82, green: 0.42, blue: 0.54, alpha: 0.14)
        }
    }
}

/// Visual treatment for the highlighted candidate pill inside the glass panel.
public enum HighlightPillStyle: String, Codable, CaseIterable, Sendable {
    /// Luminous translucent inner lens with hairline specular rim (ultra-restrained).
    case frostedLens
    /// Follows macOS system Accent Color dynamically.
    case systemAccent
    /// Warm amber-gold highlight pill.
    case warmAmber

    public var displayName: String {
        switch self {
        case .frostedLens: return "微光透镜 (Frosted)"
        case .systemAccent: return "系统强调色 (Accent)"
        case .warmAmber: return "暖金点缀 (Amber)"
        }
    }
}

/// User-facing visual & behavioral preferences for `RimeLiquid`, persisted as clean JSON.
public struct LiquidAppearance: Codable, Equatable, Sendable {
    public var layoutMode: CandidateLayoutMode
    public var glassStyle: GlassMaterialStyle
    public var tintPreset: GlassTintPreset
    public var highlightStyle: HighlightPillStyle
    public var fontSize: CGFloat
    public var candidateSpacing: CGFloat
    public var showInlinePreedit: Bool
    public var showPagingIndicators: Bool
    public var animateHighlight: Bool

    public init(
        layoutMode: CandidateLayoutMode = .horizontalCapsule,
        glassStyle: GlassMaterialStyle = .regular,
        tintPreset: GlassTintPreset = .adaptive,
        highlightStyle: HighlightPillStyle = .frostedLens,
        fontSize: CGFloat = 15.5,
        candidateSpacing: CGFloat = 4.0,
        showInlinePreedit: Bool = true,
        showPagingIndicators: Bool = true,
        animateHighlight: Bool = true
    ) {
        self.layoutMode = layoutMode
        self.glassStyle = glassStyle
        self.tintPreset = tintPreset
        self.highlightStyle = highlightStyle
        self.fontSize = min(max(fontSize, 12), 24)
        self.candidateSpacing = min(max(candidateSpacing, 0), 14)
        self.showInlinePreedit = showInlinePreedit
        self.showPagingIndicators = showPagingIndicators
        self.animateHighlight = animateHighlight
    }

    public static let `default` = LiquidAppearance()

    public static var configFileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/rime-liquid", isDirectory: true)
            .appendingPathComponent("appearance.json")
    }

    public static func load(from url: URL = configFileURL) -> LiquidAppearance {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(LiquidAppearance.self, from: data) else {
            return .default
        }
        return decoded
    }

    public func save(to url: URL = configFileURL) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        let tmp = dir.appendingPathComponent(".appearance.\(ProcessInfo.processInfo.processIdentifier).tmp")
        try data.write(to: tmp, options: .atomic)
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
        } else {
            try FileManager.default.moveItem(at: tmp, to: url)
        }
    }
}

/// Distributed notification posted when `LiquidPreview` saves updated appearance settings,
/// so the live IME process hot-reloads immediately without restart.
public enum LiquidAppearanceSync {
    public static let didChangeNotification = Notification.Name("com.shiki.rime-liquid.appearanceDidChange")

    public static func notifyChanged() {
        DistributedNotificationCenter.default().postNotificationName(
            didChangeNotification,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }
}
