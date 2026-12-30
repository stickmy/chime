import AppKit
import LiquidUI
import RimeEngine
import SwiftUI

enum PreviewBackdrop: String, CaseIterable, Identifiable {
    case tahoeMesh = "液态渐变"
    case lightDoc = "浅色文档"
    case darkEditor = "深色代码"

    var id: String { rawValue }
}

@MainActor
final class PreviewModel: ObservableObject {
    @Published var appearance: LiquidAppearance = LiquidAppearance.load()
    @Published var backdrop: PreviewBackdrop = .tahoeMesh
    @Published var selectedIndex: Int = 0
    @Published var pageNumber: Int = 0
    @Published var saveStatus: String?

    let samplePages: [[Candidate]] = [
        [
            Candidate(index: 0, label: "1", text: "液态玻璃"),
            Candidate(index: 1, label: "2", text: "灵动", comment: "líng dòng"),
            Candidate(index: 2, label: "3", text: "优雅"),
            Candidate(index: 3, label: "4", text: "克制"),
            Candidate(index: 4, label: "5", text: "丝滑"),
        ],
        [
            Candidate(index: 0, label: "1", text: "中州韵"),
            Candidate(index: 1, label: "2", text: "雾凇拼音"),
            Candidate(index: 2, label: "3", text: "质感"),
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
        let preedit = Preedit(text: "ye tai bo li", caretCharacterOffset: 12, selectionRange: 0..<12)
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
            LiquidAppearanceSync.notifyChanged()
            saveStatus = "已保存并同步到输入法"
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
        let view = CandidatePanelView(frame: .zero)
        view.interactionDelegate = context.coordinator
        return view
    }

    func updateNSView(_ nsView: CandidatePanelView, context: Context) {
        context.coordinator.onSelect = onSelect
        context.coordinator.onPageChange = onPageChange
        nsView.appearance = NSAppearance(named: isDarkBackdrop ? .darkAqua : .aqua)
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
                .frame(minWidth: 460, idealWidth: 540, maxWidth: .infinity, maxHeight: .infinity)
            inspectorPane
                .frame(minWidth: 290, idealWidth: 320, maxWidth: 360, maxHeight: .infinity)
        }
        .frame(minWidth: 780, minHeight: 500)
    }

    private var stagePane: some View {
        ZStack {
            backdropLayer

            VStack(spacing: 22) {
                Picker("背景场景", selection: $model.backdrop) {
                    ForEach(PreviewBackdrop.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 280)

                Spacer()

                VStack(alignment: .leading, spacing: 10) {
                    if model.appearance.showInlinePreedit {
                        HStack(spacing: 4) {
                            Text("在 macOS 26 上体验")
                                .foregroundStyle(stagePrimaryText)
                            Text("ye tai bo li")
                                .underline()
                                .foregroundStyle(stagePrimaryText)
                        }
                        .font(.system(size: 16))
                    }

                    LiveCandidatePanelRepresentable(
                        snapshot: model.currentSnapshot,
                        appearance: model.appearance,
                        isDarkBackdrop: model.backdrop != .lightDoc,
                        onSelect: { idx in model.selectedIndex = idx },
                        onPageChange: { back in model.changePage(backward: back) }
                    )
                    .fixedSize()
                }
                .padding(24)

                Spacer()

                HStack(spacing: 12) {
                    Button("← 上一项") { model.stepHighlight(-1) }
                    Button("下一项 →") { model.stepHighlight(1) }
                    Divider().frame(height: 16)
                    Button("上一页") { model.changePage(backward: true) }
                        .disabled(model.pageNumber == 0)
                    Button("下一页") { model.changePage(backward: false) }
                        .disabled(model.pageNumber >= model.samplePages.count - 1)
                }
                .buttonStyle(.bordered)
                .padding(.bottom, 16)
            }
            .padding(20)
            .environment(\.colorScheme, model.backdrop == .lightDoc ? .light : .dark)
        }
    }

    private var stagePrimaryText: Color {
        switch model.backdrop {
        case .lightDoc: return Color(red: 0.12, green: 0.13, blue: 0.15)
        case .tahoeMesh, .darkEditor: return .white
        }
    }

    @ViewBuilder
    private var backdropLayer: some View {
        switch model.backdrop {
        case .tahoeMesh:
            LinearGradient(
                colors: [
                    Color(red: 0.10, green: 0.18, blue: 0.34),
                    Color(red: 0.22, green: 0.14, blue: 0.36),
                    Color(red: 0.08, green: 0.26, blue: 0.32),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .overlay(
                ZStack {
                    Circle()
                        .fill(Color.orange.opacity(0.32))
                        .frame(width: 260, height: 260)
                        .blur(radius: 60)
                        .offset(x: -110, y: -60)
                    Circle()
                        .fill(Color.cyan.opacity(0.28))
                        .frame(width: 280, height: 280)
                        .blur(radius: 70)
                        .offset(x: 130, y: 70)
                }
            )
        case .lightDoc:
            Color(red: 0.985, green: 0.982, blue: 0.972)
                .overlay(
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(0..<10, id: \.self) { idx in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color.black.opacity(idx % 3 == 0 ? 0.10 : 0.055))
                                .frame(width: CGFloat(240 + (idx * 47) % 180), height: 9)
                        }
                    }
                    .padding(44),
                    alignment: .topLeading
                )
        case .darkEditor:
            Color(red: 0.09, green: 0.095, blue: 0.12)
                .overlay(
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(0..<10, id: \.self) { idx in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color.white.opacity(idx % 3 == 0 ? 0.11 : 0.06))
                                .frame(width: CGFloat(210 + (idx * 61) % 200), height: 9)
                        }
                    }
                    .padding(44),
                    alignment: .topLeading
                )
        }
    }

    private var inspectorPane: some View {
        Form {
            Section("布局与材质") {
                Picker("候选栏形态", selection: $model.appearance.layoutMode) {
                    ForEach(CandidateLayoutMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                Picker("玻璃材质", selection: $model.appearance.glassStyle) {
                    ForEach(GlassMaterialStyle.allCases, id: \.self) { style in
                        Text(style.displayName).tag(style)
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
                VStack(alignment: .leading) {
                    Text("字号：\(model.appearance.fontSize, specifier: "%.1f") pt")
                    Slider(value: $model.appearance.fontSize, in: 12...22, step: 0.5)
                }
                VStack(alignment: .leading) {
                    Text("候选间距：\(model.appearance.candidateSpacing, specifier: "%.0f") pt")
                    Slider(value: $model.appearance.candidateSpacing, in: 0...12, step: 1)
                }
            }

            Section("交互细节") {
                Toggle("行内预编辑 (Inline Preedit)", isOn: $model.appearance.showInlinePreedit)
                Toggle("翻页箭头指示", isOn: $model.appearance.showPagingIndicators)
                Toggle("弹性高亮滑块动画", isOn: $model.appearance.animateHighlight)
            }

            Section {
                HStack {
                    Button("恢复默认") {
                        model.appearance = .default
                    }
                    Spacer()
                    Button("保存并应用") {
                        model.saveAppearance()
                    }
                    .buttonStyle(.borderedProminent)
                }
                if let status = model.saveStatus {
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

@MainActor
private func launchPreview() {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)

    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 880, height: 540),
        styleMask: [.titled, .closable, .miniaturizable, .resizable],
        backing: .buffered,
        defer: false
    )
    window.title = "Rime Liquid · 外观预览与设置"
    window.center()
    window.contentView = NSHostingView(rootView: LiquidPreviewRootView())
    window.makeKeyAndOrderFront(nil)
    app.activate(ignoringOtherApps: true)
    app.run()
}

launchPreview()
