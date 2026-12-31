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

/// Color appearance polarity for the floating candidate panel & status badge.
public enum PanelColorScheme: String, Codable, CaseIterable, Sendable {
    case system
    case light
    case dark

    public var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色玻璃"
        case .dark: return "深色玻璃"
        }
    }

    public var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }

    /// Reads the live global macOS Dark Mode preference directly from CFPreferences.
    /// Necessary because `LSBackgroundOnly` InputMethodKit servers may not automatically refresh
    /// `NSApp.effectiveAppearance` when the user toggles System Settings -> Appearance live.
    public static var isSystemDarkMode: Bool {
        let value = CFPreferencesCopyAppValue("AppleInterfaceStyle" as CFString, kCFPreferencesAnyApplication) as? String
        return value?.caseInsensitiveCompare("Dark") == .orderedSame
    }

    /// Returns a concrete `.aqua` or `.darkAqua` appearance, resolving `.system` against live macOS state.
    public func resolvedNSAppearance() -> NSAppearance? {
        switch self {
        case .system:
            return NSAppearance(named: Self.isSystemDarkMode ? .darkAqua : .aqua)
        case .light:
            return NSAppearance(named: .aqua)
        case .dark:
            return NSAppearance(named: .darkAqua)
        }
    }
}

/// Subtle optical tint preset applied to `LiquidGlassSurfaceView`.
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
        case .frostedLens: return "微光透镜"
        case .systemAccent: return "系统强调色"
        case .warmAmber: return "暖金点缀"
        }
    }
}

/// User-facing visual & behavioral preferences for `RimeLiquid`, persisted as clean JSON.
public struct LiquidAppearance: Codable, Equatable, Sendable {
    public var layoutMode: CandidateLayoutMode
    public var colorScheme: PanelColorScheme
    public var tintPreset: GlassTintPreset
    public var highlightStyle: HighlightPillStyle
    public var fontSize: CGFloat
    public var candidateSpacing: CGFloat
    public var showInlinePreedit: Bool
    public var showPagingIndicators: Bool
    public var animateHighlight: Bool

    public init(
        layoutMode: CandidateLayoutMode = .horizontalCapsule,
        colorScheme: PanelColorScheme = .system,
        tintPreset: GlassTintPreset = .adaptive,
        highlightStyle: HighlightPillStyle = .frostedLens,
        fontSize: CGFloat = 15.5,
        candidateSpacing: CGFloat = 4.0,
        showInlinePreedit: Bool = true,
        showPagingIndicators: Bool = true,
        animateHighlight: Bool = true
    ) {
        self.layoutMode = layoutMode
        self.colorScheme = colorScheme
        self.tintPreset = tintPreset
        self.highlightStyle = highlightStyle
        self.fontSize = min(max(fontSize, 12), 24)
        self.candidateSpacing = min(max(candidateSpacing, 0), 14)
        self.showInlinePreedit = showInlinePreedit
        self.showPagingIndicators = showPagingIndicators
        self.animateHighlight = animateHighlight
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.layoutMode = try c.decodeIfPresent(CandidateLayoutMode.self, forKey: .layoutMode) ?? .horizontalCapsule
        self.colorScheme = try c.decodeIfPresent(PanelColorScheme.self, forKey: .colorScheme) ?? .system
        self.tintPreset = try c.decodeIfPresent(GlassTintPreset.self, forKey: .tintPreset) ?? .adaptive
        self.highlightStyle = try c.decodeIfPresent(HighlightPillStyle.self, forKey: .highlightStyle) ?? .frostedLens
        let rawFont = try c.decodeIfPresent(CGFloat.self, forKey: .fontSize) ?? 15.5
        self.fontSize = min(max(rawFont, 12), 24)
        let rawSpacing = try c.decodeIfPresent(CGFloat.self, forKey: .candidateSpacing) ?? 4.0
        self.candidateSpacing = min(max(rawSpacing, 0), 14)
        self.showInlinePreedit = try c.decodeIfPresent(Bool.self, forKey: .showInlinePreedit) ?? true
        self.showPagingIndicators = try c.decodeIfPresent(Bool.self, forKey: .showPagingIndicators) ?? true
        self.animateHighlight = try c.decodeIfPresent(Bool.self, forKey: .animateHighlight) ?? true
    }

    public static let `default` = LiquidAppearance()

    public static var configFileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/chime", isDirectory: true)
            .appendingPathComponent("appearance.json")
    }

    private static var legacyConfigFileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/rime-liquid", isDirectory: true)
            .appendingPathComponent("appearance.json")
    }

    public static func load(from url: URL = configFileURL) -> LiquidAppearance {
        if let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(LiquidAppearance.self, from: data) {
            return decoded
        }
        if url == configFileURL,
           let legacyData = try? Data(contentsOf: legacyConfigFileURL),
           let decoded = try? JSONDecoder().decode(LiquidAppearance.self, from: legacyData) {
            return decoded
        }
        return .default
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

/// Distributed notifications bridging `LiquidPreview` (Preferences helper) and the live IME process.
public enum LiquidAppearanceSync {
    public static let didChangeNotification = Notification.Name("com.stickmy.inputmethod.Chime.appearanceDidChange")
    public static let checkForUpdatesNotification = Notification.Name("com.stickmy.inputmethod.Chime.checkForUpdates")

    public static func notifyChanged() {
        DistributedNotificationCenter.default().postNotificationName(
            didChangeNotification,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    public static func requestUpdateCheck() {
        DistributedNotificationCenter.default().postNotificationName(
            checkForUpdatesNotification,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }
}
