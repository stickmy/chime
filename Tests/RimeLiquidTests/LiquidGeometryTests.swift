import AppKit
import CoreGraphics
import RimeEngine
import Testing
@testable import LiquidUI

@Suite("LiquidGeometry")
struct LiquidGeometryTests {
    private func sampleMeasured(_ count: Int = 5) -> [LiquidGeometry.MeasuredCandidate] {
        (0..<count).map { i in
            LiquidGeometry.MeasuredCandidate(
                index: i,
                labelSize: CGSize(width: 8, height: 14),
                textSize: CGSize(width: 32, height: 20),
                commentSize: .zero
            )
        }
    }

    @Test("Horizontal capsule without preedit header has exact concentric capsule radii")
    func horizontalConcentricRadii() {
        let appearance = LiquidAppearance(layoutMode: .horizontalCapsule, showInlinePreedit: true)
        let layout = LiquidGeometry.computeLayout(
            candidates: sampleMeasured(5),
            preeditSize: nil,
            hasPreviousPage: false,
            hasNextPage: true,
            appearance: appearance
        )

        #expect(layout.items.count == 5)
        #expect(layout.outerCornerRadius == layout.panelSize.height / 2.0)
        // Outer inset is 5pt, so highlight pill corner radius is strictly concentric (outer - 5)
        #expect(layout.highlightCornerRadius == layout.outerCornerRadius - 5.0)
        #expect(layout.prevPageRect != nil)
        #expect(layout.nextPageRect != nil)
    }

    @Test("Vertical card stacks candidates top-to-bottom in AppKit coordinates")
    func verticalCardOrder() {
        let appearance = LiquidAppearance(layoutMode: .verticalCard, showInlinePreedit: false)
        let layout = LiquidGeometry.computeLayout(
            candidates: sampleMeasured(4),
            preeditSize: CGSize(width: 80, height: 18),
            hasPreviousPage: false,
            hasNextPage: false,
            appearance: appearance
        )

        #expect(layout.items.count == 4)
        #expect(layout.preeditFrame != nil)
        // Index 0 has higher Y than index 1 in AppKit bottom-left coordinates
        #expect(layout.items[0].frame.minY > layout.items[1].frame.minY)
        #expect(layout.items[1].frame.minY > layout.items[2].frame.minY)
        #expect(layout.highlightCornerRadius == layout.outerCornerRadius - 6.0)
    }

    @Test("Panel places below caret normally and flips above caret near screen bottom")
    func placementAndBottomFlip() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let panelSize = CGSize(width: 320, height: 42)

        // Comfortable middle-of-screen caret -> placed below
        let midCaret = CGRect(x: 400, y: 500, width: 2, height: 20)
        let below = LiquidGeometry.placePanel(size: panelSize, caretRect: midCaret, visibleFrame: screen)
        #expect(below.maxY < midCaret.minY)

        // Caret near bottom edge -> flips above caret
        let lowCaret = CGRect(x: 400, y: 20, width: 2, height: 20)
        let above = LiquidGeometry.placePanel(size: panelSize, caretRect: lowCaret, visibleFrame: screen)
        #expect(above.minY > lowCaret.maxY)

        // Caret near right edge -> clamped inside screen
        let rightCaret = CGRect(x: 1380, y: 500, width: 2, height: 20)
        let clamped = LiquidGeometry.placePanel(size: panelSize, caretRect: rightCaret, visibleFrame: screen)
        #expect(clamped.maxX <= screen.maxX - 10)
    }

    @Test("Switching horizontal <-> vertical keeps NSGlassEffectView frame strictly matched after host resize")
    @MainActor
    func glassSubviewFrameInvariantOnOrientationSwitch() {
        let candidates = [
            Candidate(index: 0, label: "1", text: "液态玻璃"),
            Candidate(index: 1, label: "2", text: "灵动", comment: "líng dòng"),
            Candidate(index: 2, label: "3", text: "优雅"),
            Candidate(index: 3, label: "4", text: "克制"),
            Candidate(index: 4, label: "5", text: "丝滑"),
        ]
        let page = CandidatePage(pageNumber: 0, pageSize: 5, isLastPage: false, highlightedIndex: 0, candidates: candidates)
        let snapshot = CompositionSnapshot(preedit: nil, commitPreview: "液态玻璃", page: page)

        let view = CandidatePanelView(frame: .zero)
        let horizontal = LiquidAppearance(layoutMode: .horizontalCapsule)
        let hSize = view.update(snapshot: snapshot, appearance: horizontal, animated: false)
        view.frame = CGRect(origin: .zero, size: hSize)
        view.layoutSubtreeIfNeeded()
        #expect(view.subviews.first?.frame == CGRect(origin: .zero, size: hSize))

        // Switch to vertical and resize host frame AFTER update() — reproducing NSPanel & SwiftUI sequence
        let vertical = LiquidAppearance(layoutMode: .verticalCard)
        let vSize = view.update(snapshot: snapshot, appearance: vertical, animated: true)
        view.frame = CGRect(origin: .zero, size: vSize)
        view.layoutSubtreeIfNeeded()

        let glassFrame = view.subviews.first?.frame ?? .zero
        #expect(glassFrame == CGRect(origin: .zero, size: vSize))
        #expect(glassFrame.width > 120)
        #expect(glassFrame.height > 120)

        // Switch back to horizontal and verify again
        let hSize2 = view.update(snapshot: snapshot, appearance: horizontal, animated: true)
        view.frame = CGRect(origin: .zero, size: hSize2)
        view.layoutSubtreeIfNeeded()
        #expect(view.subviews.first?.frame == CGRect(origin: .zero, size: hSize2))
    }

    @Test("LiquidGlassSurfaceView enforces always-active crystalline blur for non-activating IME panels")
    @MainActor
    func alwaysActiveGlassSurfaceInvariant() {
        let surface = LiquidGlassSurfaceView(blendingMode: .behindWindow)
        surface.frame = CGRect(x: 0, y: 0, width: 300, height: 44)
        surface.configure(cornerRadius: 22, glassStyle: .clear, tintPreset: .adaptive)
        surface.layoutSubtreeIfNeeded()

        let effectViews = surface.subviews.compactMap { $0 as? NSVisualEffectView }
        #expect(effectViews.count == 1)
        #expect(effectViews.first?.state == .active)
        #expect(effectViews.first?.blendingMode == .behindWindow)
        #expect(effectViews.first?.frame == surface.bounds)
        #expect((effectViews.first?.alphaValue ?? 1.0) < 0.85)
    }
}
