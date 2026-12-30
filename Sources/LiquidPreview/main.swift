import AppKit
import ImageIO
import LiquidUI
import RimeEngine
import SwiftUI

enum PreviewBackdrop: String, CaseIterable, Identifiable {
    case desktopWallpaper = "桌面壁纸"
    case lightDoc = "浅色文档"
    case darkEditor = "深色代码"

    var id: String { rawValue }
}

private enum DesktopWallpaperLoader {
    struct LoadedWallpaper {
        let image: NSImage
        let isDark: Bool
    }

    static func loadCurrent() -> LoadedWallpaper? {
        guard let screen = NSScreen.main ?? NSScreen.screens.first,
              let url = NSWorkspace.shared.desktopImageURL(for: screen),
              let cgImage = loadDownsampledCGImage(from: url, maxPixelSize: 1600) else {
            return nil
        }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        let isDark = averageLuminance(of: cgImage) < 0.56
        return LoadedWallpaper(image: image, isDark: isDark)
    }

    private static func loadDownsampledCGImage(from url: URL, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func averageLuminance(of image: CGImage) -> Double {
        let sampleSize = 16
        var pixels = [UInt8](repeating: 0, count: sampleSize * sampleSize * 4)
        guard let ctx = CGContext(
            data: &pixels,
            width: sampleSize,
            height: sampleSize,
            bitsPerComponent: 8,
            bytesPerRow: sampleSize * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return 0.4
        }
        ctx.interpolationQuality = .low
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: sampleSize, height: sampleSize))

        var sum = 0.0
        let count = sampleSize * sampleSize
        for i in 0..<count {
            let r = Double(pixels[i * 4]) / 255.0
            let g = Double(pixels[i * 4 + 1]) / 255.0
            let b = Double(pixels[i * 4 + 2]) / 255.0
            sum += 0.2126 * r + 0.7152 * g + 0.0722 * b
        }
        return sum / Double(count)
    }
}

@MainActor
final class PreviewModel: ObservableObject {
    @Published var appearance: LiquidAppearance
    @Published var savedAppearance: LiquidAppearance
    @Published var backdrop: PreviewBackdrop = .desktopWallpaper
    @Published var selectedIndex: Int = 0
    @Published var pageNumber: Int = 0
    @Published var saveStatus: String?

    let desktopWallpaper: NSImage?
    let isDesktopWallpaperDark: Bool

    init() {
        let loaded = LiquidAppearance.load()
        self.appearance = loaded
        self.savedAppearance = loaded
        let wallpaper = DesktopWallpaperLoader.loadCurrent()
        self.desktopWallpaper = wallpaper?.image
        self.isDesktopWallpaperDark = wallpaper?.isDark ?? true
    }

    var hasUnsavedChanges: Bool {
        appearance != savedAppearance
    }

    let samplePages: [[Candidate]] = [
        [
            Candidate(index: 0, label: "1", text: "清韵"),
            Candidate(index: 1, label: "2", text: "晴云", comment: "qíng yún"),
            Candidate(index: 2, label: "3", text: "轻匀"),
            Candidate(index: 3, label: "4", text: "清润"),
            Candidate(index: 4, label: "5", text: "庆云"),
        ],
        [
            Candidate(index: 0, label: "1", text: "中州韵"),
            Candidate(index: 1, label: "2", text: "雾凇拼音"),
            Candidate(index: 2, label: "3", text: "克制"),
            Candidate(index: 3, label: "4", text: "通透"),
            Candidate(index: 4, label: "5", text: "极简"),
        ],
    ]

    var currentSnapshot: CompositionSnapshot {
        let candidates = samplePages[pageNumber]
        let page = CandidatePage(
            pageNumber: pageNumber,
            pageSize: candidates.count,
            isLastPage: pageNumber >= samplePages.count - 1,
            highlightedIndex: min(selectedIndex, candidates.count - 1),
            candidates: candidates
        )
        let preedit = Preedit(text: "qing yun", caretCharacterOffset: 8, selectionRange: 0..<8)
        return CompositionSnapshot(preedit: preedit, commitPreview: candidates[page.highlightedIndex].text, page: page)
    }

    func stepHighlight(_ delta: Int) {
        let count = samplePages[pageNumber].count
        selectedIndex = (selectedIndex + delta + count) % count
    }

    func changePage(backward: Bool) {
        let next = backward ? max(0, pageNumber - 1) : min(samplePages.count - 1, pageNumber + 1)
        if next != pageNumber {
            pageNumber = next
            selectedIndex = 0
        }
    }

    func saveAppearance() {
        do {
            try appearance.save()
            savedAppearance = appearance
            LiquidAppearanceSync.notifyChanged()
            saveStatus = "已应用到输入法"
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                self?.saveStatus = nil
            }
        } catch {
            saveStatus = "保存失败：\(error.localizedDescription)"
        }
    }
}

/// Bridges the exact same AppKit `CandidatePanelView` used by the live IME into SwiftUI.
struct LiveCandidatePanelRepresentable: NSViewRepresentable {
    let snapshot: CompositionSnapshot
    let appearance: LiquidAppearance
    let isDarkBackdrop: Bool
    let onSelect: (Int) -> Void
    let onPageChange: (Bool) -> Void

    final class Coordinator: NSObject, CandidatePanelInteractionDelegate {
        var onSelect: (Int) -> Void
        var onPageChange: (Bool) -> Void

        init(onSelect: @escaping (Int) -> Void, onPageChange: @escaping (Bool) -> Void) {
            self.onSelect = onSelect
            self.onPageChange = onPageChange
        }

        func candidatePanelDidSelect(index: Int) {
            onSelect(index)
        }

        func candidatePanelDidHover(index: Int) {}

        func candidatePanelDidRequestPageChange(backward: Bool) {
            onPageChange(backward)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onSelect: onSelect, onPageChange: onPageChange)
    }

    func makeNSView(context: Context) -> CandidatePanelView {
        let view = CandidatePanelView(frame: .zero, blendingMode: .withinWindow)
        view.interactionDelegate = context.coordinator
        return view
    }

    func updateNSView(_ nsView: CandidatePanelView, context: Context) {
        context.coordinator.onSelect = onSelect
        context.coordinator.onPageChange = onPageChange
        nsView.appearance = appearance.colorScheme.nsAppearance
            ?? NSAppearance(named: isDarkBackdrop ? .darkAqua : .aqua)
        _ = nsView.update(snapshot: snapshot, appearance: appearance, animated: true)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: CandidatePanelView, context: Context) -> CGSize? {
        nsView.measureSize(for: snapshot, appearance: appearance)
    }
}

struct LiquidPreviewRootView: View {
    @StateObject private var model = PreviewModel()

    var body: some View {
        HSplitView {
            stagePane
                .frame(minWidth: 480, idealWidth: 560, maxWidth: .infinity, maxHeight: .infinity)
            inspectorPane
                .frame(minWidth: 320, idealWidth: 340, maxWidth: 380, maxHeight: .infinity)
        }
        .frame(minWidth: 840, minHeight: 590)
    }

    private var isStageDark: Bool {
        switch model.backdrop {
        case .desktopWallpaper: return model.isDesktopWallpaperDark
        case .lightDoc: return false
        case .darkEditor: return true
        }
    }

    private var stagePane: some View {
        ZStack {
            backdropLayer
                .clipped()

            VStack(spacing: 20) {
                HStack(spacing: 10) {
                    Text("背景模拟")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Picker("背景模拟", selection: $model.backdrop) {
                        ForEach(PreviewBackdrop.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 250)
                }
                .padding(.leading, 14)
                .padding(.trailing, 7)
                .padding(.vertical, 5)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(isStageDark ? Color.white.opacity(0.12) : Color.black.opacity(0.08), lineWidth: 0.5)
                )

                Spacer()

                VStack(alignment: .leading, spacing: 10) {
                    if model.appearance.showInlinePreedit {
                        HStack(spacing: 4) {
                            Text("在 macOS 上体验")
                                .foregroundStyle(stagePrimaryText)
                            Text("qing yun")
                                .underline()
                                .foregroundStyle(stagePrimaryText)
                        }
                        .font(.system(size: 16))
                        .shadow(color: model.backdrop == .desktopWallpaper && isStageDark ? .black.opacity(0.35) : .clear, radius: 6, y: 1)
                    }

                    LiveCandidatePanelRepresentable(
                        snapshot: model.currentSnapshot,
                        appearance: model.appearance,
                        isDarkBackdrop: isStageDark,
                        onSelect: { idx in model.selectedIndex = idx },
                        onPageChange: { back in model.changePage(backward: back) }
                    )
                    .fixedSize()
                }
                .padding(24)

                Spacer()

                HStack(spacing: 10) {
                    Button("← 上一项") { model.stepHighlight(-1) }
                    Button("下一项 →") { model.stepHighlight(1) }
                    Divider().frame(height: 14)
                    Button("上一页") { model.changePage(backward: true) }
                        .disabled(model.pageNumber == 0)
                    Button("下一页") { model.changePage(backward: false) }
                        .disabled(model.pageNumber >= model.samplePages.count - 1)
                }
                .buttonStyle(.bordered)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(isStageDark ? Color.white.opacity(0.12) : Color.black.opacity(0.08), lineWidth: 0.5)
                )
                .padding(.bottom, 8)
            }
            .padding(20)
            .environment(\.colorScheme, isStageDark ? .dark : .light)
        }
    }

    private var stagePrimaryText: Color {
        isStageDark ? .white : Color(red: 0.12, green: 0.13, blue: 0.15)
    }

    @ViewBuilder
    private var backdropLayer: some View {
        switch model.backdrop {
        case .desktopWallpaper:
            if let wallpaper = model.desktopWallpaper {
                GeometryReader { proxy in
                    Image(nsImage: wallpaper)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                }
            } else {
                // Restrained neutral architectural fallback if wallpaper cannot be read
                LinearGradient(
                    colors: [
                        Color(red: 0.14, green: 0.15, blue: 0.17),
                        Color(red: 0.18, green: 0.19, blue: 0.22),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        case .lightDoc:
            Color(red: 0.985, green: 0.982, blue: 0.974)
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("关于克制与通透")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(Color.black.opacity(0.28))

                        Text("优秀的输入法应当像一层空气：当思路流动时，候选栏轻盈浮现于光标之下，不喧宾夺主，也不遮挡上下文的阅读节奏。")
                            .font(.system(size: 14.5))
                            .lineSpacing(7)
                            .foregroundStyle(Color.black.opacity(0.20))

                        Spacer().frame(height: 54)

                        Text("在 macOS 26 的 Liquid Glass 材质下，折射、边缘高光与同心圆角共同构成了柔和的空间层次。即便叠加在密排文档之上，文字依然清晰易读。")
                            .font(.system(size: 14.5))
                            .lineSpacing(7)
                            .foregroundStyle(Color.black.opacity(0.20))

                        Text("每一次敲击都有恰到好处的阻尼与反馈。")
                            .font(.system(size: 14.5))
                            .foregroundStyle(Color.black.opacity(0.16))
                    }
                    .frame(maxWidth: 440, alignment: .leading)
                    .padding(.top, 82)
                    .padding(.horizontal, 44)
                }
        case .darkEditor:
            Color(red: 0.095, green: 0.10, blue: 0.125)
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 7) {
                        codeLine(1, [("import ", .purple), ("AppKit", .cyan)])
                        codeLine(2, [("", .clear)])
                        codeLine(3, [("final class ", .purple), ("CandidatePanelView", .mint), (": ", .white), ("NSView", .cyan), (" {", .white)])
                        codeLine(4, [("    private let ", .purple), ("glassView", .white), (" = ", .white), ("NSGlassEffectView", .cyan), ("()", .white)])
                        codeLine(5, [("    private let ", .purple), ("springDamping", .white), (": ", .white), ("CGFloat", .cyan), (" = ", .white), ("34.0", .orange)])
                        codeLine(6, [("", .clear)])
                        codeLine(7, [("    // 同心圆角：R_outer = R_inner + inset", .gray)])
                        codeLine(8, [("    func ", .purple), ("update", .blue), ("(snapshot: ", .white), ("CompositionSnapshot", .cyan), (") {", .white)])
                        codeLine(9, [("        glassView.cornerRadius = layout.outerCornerRadius", .white)])
                        codeLine(10, [("        applyHighlightPill(animated: ", .white), ("true", .orange), (")", .white)])
                        codeLine(11, [("    }", .white)])
                        codeLine(12, [("}", .white)])
                    }
                    .font(.system(size: 12.5, design: .monospaced))
                    .opacity(0.42)
                    .padding(.top, 82)
                    .padding(.horizontal, 36)
                }
        }
    }

    private func codeLine(_ number: Int, _ tokens: [(String, Color)]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(String(format: "%2d  ", number))
                .foregroundStyle(Color.white.opacity(0.28))
            ForEach(Array(tokens.enumerated()), id: \.offset) { _, token in
                Text(token.0).foregroundStyle(token.1)
            }
        }
    }

    private var inspectorPane: some View {
        VStack(spacing: 0) {
            Form {
                Section("布局与外观") {
                    Picker("候选栏形态", selection: $model.appearance.layoutMode) {
                        ForEach(CandidateLayoutMode.allCases, id: \.self) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    Picker("外观模式", selection: $model.appearance.colorScheme) {
                        ForEach(PanelColorScheme.allCases, id: \.self) { scheme in
                            Text(scheme.displayName).tag(scheme)
                        }
                    }
                    Picker("玻璃色温", selection: $model.appearance.tintPreset) {
                        ForEach(GlassTintPreset.allCases, id: \.self) { preset in
                            Text(preset.displayName).tag(preset)
                        }
                    }
                    Picker("选中高亮", selection: $model.appearance.highlightStyle) {
                        ForEach(HighlightPillStyle.allCases, id: \.self) { style in
                            Text(style.displayName).tag(style)
                        }
                    }
                }

                Section("排版与间距") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("字号")
                            Spacer()
                            Text("\(model.appearance.fontSize, specifier: "%.1f") pt")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $model.appearance.fontSize, in: 12...22, step: 0.5)
                            .labelsHidden()
                    }
                    .padding(.vertical, 2)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("候选间距")
                            Spacer()
                            Text("\(model.appearance.candidateSpacing, specifier: "%.0f") pt")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $model.appearance.candidateSpacing, in: 0...12, step: 1)
                            .labelsHidden()
                    }
                    .padding(.vertical, 2)
                }

                Section("交互细节") {
                    Toggle("行内预编辑", isOn: $model.appearance.showInlinePreedit)
                    Toggle("翻页箭头指示", isOn: $model.appearance.showPagingIndicators)
                    Toggle("弹性高亮滑块动画", isOn: $model.appearance.animateHighlight)
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack(spacing: 10) {
                Button("恢复默认") {
                    model.appearance = .default
                }

                Spacer()

                if let status = model.saveStatus {
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .transition(.opacity)
                } else if model.hasUnsavedChanges {
                    Text("未保存")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Button("保存并应用") {
                    model.saveAppearance()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("s", modifiers: .command)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.bar)
        }
    }
}

@MainActor
private final class PreviewAppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@MainActor
private func buildMainMenu() -> NSMenu {
    let mainMenu = NSMenu()

    // App menu (Cmd+Q / Cmd+H)
    let appMenuItem = NSMenuItem()
    let appMenu = NSMenu(title: "清韵")
    appMenu.addItem(
        withTitle: "隐藏清韵",
        action: #selector(NSApplication.hide(_:)),
        keyEquivalent: "h"
    )
    let hideOthers = appMenu.addItem(
        withTitle: "隐藏其他",
        action: #selector(NSApplication.hideOtherApplications(_:)),
        keyEquivalent: "h"
    )
    hideOthers.keyEquivalentModifierMask = [.command, .option]
    appMenu.addItem(
        withTitle: "全部显示",
        action: #selector(NSApplication.unhideAllApplications(_:)),
        keyEquivalent: ""
    )
    appMenu.addItem(.separator())
    appMenu.addItem(
        withTitle: "退出清韵外观设置",
        action: #selector(NSApplication.terminate(_:)),
        keyEquivalent: "q"
    )
    appMenuItem.submenu = appMenu
    mainMenu.addItem(appMenuItem)

    // Window menu (Cmd+W / Cmd+M)
    let windowMenuItem = NSMenuItem()
    let windowMenu = NSMenu(title: "窗口")
    windowMenu.addItem(
        withTitle: "关闭窗口",
        action: #selector(NSWindow.performClose(_:)),
        keyEquivalent: "w"
    )
    windowMenu.addItem(
        withTitle: "最小化",
        action: #selector(NSWindow.performMiniaturize(_:)),
        keyEquivalent: "m"
    )
    windowMenuItem.submenu = windowMenu
    mainMenu.addItem(windowMenuItem)

    return mainMenu
}

@MainActor
private func launchPreview() {
    let app = NSApplication.shared
    let delegate = PreviewAppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.mainMenu = buildMainMenu()

    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 920, height: 630),
        styleMask: [.titled, .closable, .miniaturizable, .resizable],
        backing: .buffered,
        defer: false
    )
    window.title = "清韵 · 外观设置"
    window.center()
    window.contentView = NSHostingView(rootView: LiquidPreviewRootView())
    window.makeKeyAndOrderFront(nil)
    app.activate(ignoringOtherApps: true)
    withExtendedLifetime(delegate) {
        app.run()
    }
}

launchPreview()
