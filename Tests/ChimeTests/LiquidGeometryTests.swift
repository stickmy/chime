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
        surface.configure(cornerRadius: 22, tintPreset: .adaptive)
        surface.layoutSubtreeIfNeeded()

        let effectViews = surface.subviews.compactMap { $0 as? NSVisualEffectView }
        #expect(effectViews.count == 1)
        #expect(effectViews.first?.state == .active)
        #expect(effectViews.first?.blendingMode == .behindWindow)
        #expect(effectViews.first?.frame == surface.bounds)
        #expect((effectViews.first?.alphaValue ?? 1.0) <= 0.88)
    }

    @Test("CandidatePanelView accepts first-mouse clicks in non-activating panels and routes paging chevron hits")
    @MainActor
    func nonActivatingFirstMouseAndPagingClicks() throws {
        @MainActor
        final class SpyDelegate: CandidatePanelInteractionDelegate {
            var selectedIndices: [Int] = []
            var pageRequests: [Bool] = []
            func candidatePanelDidSelect(index: Int) { selectedIndices.append(index) }
            func candidatePanelDidHover(index: Int) {}
            func candidatePanelDidRequestPageChange(backward: Bool) { pageRequests.append(backward) }
        }

        let candidates = [
            Candidate(index: 0, label: "1", text: "是"),
            Candidate(index: 1, label: "2", text: "时"),
            Candidate(index: 2, label: "3", text: "使"),
            Candidate(index: 3, label: "4", text: "式"),
            Candidate(index: 4, label: "5", text: "说"),
        ]
        let page0 = CandidatePage(pageNumber: 0, pageSize: 5, isLastPage: false, highlightedIndex: 0, candidates: candidates)
        let snapshot0 = CompositionSnapshot(preedit: nil, commitPreview: "是", page: page0)

        let host = NSView(frame: CGRect(x: 0, y: 0, width: 500, height: 120))
        let view = CandidatePanelView(frame: .zero)
        let spy = SpyDelegate()
        view.interactionDelegate = spy
        host.addSubview(view)

        let size = view.update(snapshot: snapshot0, appearance: .default, animated: false)
        view.frame = CGRect(x: 24, y: 24, width: size.width, height: size.height)
        view.layoutSubtreeIfNeeded()

        #expect(view.acceptsFirstMouse(for: nil) == true)

        let layout = try #require(view.debugCurrentLayout)
        let nextRect = try #require(layout.nextPageRect)
        let prevRect = try #require(layout.prevPageRect)

        // hitTest in host coordinates must resolve directly to CandidatePanelView (not swallowed by foreground subview)
        let nextInHost = CGPoint(x: view.frame.minX + nextRect.midX, y: view.frame.minY + nextRect.midY)
        #expect(host.hitTest(nextInHost) === view)

        // On page 0: prev is disabled (no-op), next triggers forward paging
        view.handleClick(at: CGPoint(x: prevRect.midX, y: prevRect.midY))
        #expect(spy.pageRequests.isEmpty)
        view.handleClick(at: CGPoint(x: nextRect.midX, y: nextRect.midY))
        #expect(spy.pageRequests == [false])

        // Clicking candidate #3 selects index 2
        view.handleClick(at: CGPoint(x: layout.items[2].frame.midX, y: layout.items[2].frame.midY))
        #expect(spy.selectedIndices == [2])

        // On page 1: prev triggers backward paging
        let page1 = CandidatePage(pageNumber: 1, pageSize: 5, isLastPage: true, highlightedIndex: 0, candidates: candidates)
        _ = view.update(snapshot: CompositionSnapshot(preedit: nil, commitPreview: "是", page: page1), appearance: .default, animated: false)
        view.handleClick(at: CGPoint(x: prevRect.midX, y: prevRect.midY))
        #expect(spy.pageRequests == [false, true])

        // End-to-end CandidateFloatingPanel.sendEvent test with 24pt shadowMargin offset
        let controller = CandidatePanelController(appearance: .default)
        let panelSpy = SpyDelegate()
        controller.interactionDelegate = panelSpy
        controller.show(snapshot: snapshot0, at: CGRect(x: 400, y: 500, width: 2, height: 20))
        let panelLayout = try #require(controller.debugContentView.debugCurrentLayout)
        let panelNext = try #require(panelLayout.nextPageRect)
        let margin = LiquidGlassSurfaceView.shadowMargin
        let clickInWindow = CGPoint(x: margin + panelNext.midX, y: margin + panelNext.midY)
        let clickEvent = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseDown,
                location: clickInWindow,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: controller.debugPanel.windowNumber,
                context: nil,
                eventNumber: 1,
                clickCount: 1,
                pressure: 1.0
            )
        )
        controller.debugPanel.sendEvent(clickEvent)
        #expect(panelSpy.pageRequests == [false])
        controller.hide(immediate: true)
    }

    @Test("Hover pill clears cleanly when leaving paging button or when paging resizes the panel")
    @MainActor
    func hoverPillClearsOnPagingResizeAndLeave() throws {
        let shortCandidates = [
            Candidate(index: 0, label: "1", text: "是"),
            Candidate(index: 1, label: "2", text: "时"),
            Candidate(index: 2, label: "3", text: "使"),
        ]
        let wideCandidates = [
            Candidate(index: 0, label: "1", text: "黄淮海"),
            Candidate(index: 1, label: "2", text: "合欢花"),
            Candidate(index: 2, label: "3", text: "好和坏"),
        ]
        let page0 = CandidatePage(pageNumber: 0, pageSize: 3, isLastPage: false, highlightedIndex: 0, candidates: shortCandidates)
        let page1 = CandidatePage(pageNumber: 1, pageSize: 3, isLastPage: false, highlightedIndex: 0, candidates: wideCandidates)

        let view = CandidatePanelView(frame: .zero)
        let size0 = view.update(snapshot: CompositionSnapshot(preedit: nil, commitPreview: "是", page: page0), appearance: .default, animated: false)
        view.frame = CGRect(origin: .zero, size: size0)
        let layout0 = try #require(view.debugCurrentLayout)
        let next0 = try #require(layout0.nextPageRect)

        // Hover over '>' button shows hover pill at nextPageRect
        view.handleMouseMoved(at: CGPoint(x: next0.midX, y: next0.midY))
        #expect(view.debugHoverPillOpacity == 1)
        #expect(view.debugHoverPillFrame == next0)

        // Moving off '>' into empty divider/margin space must clear hover pill immediately
        view.handleMouseMoved(at: CGPoint(x: 2, y: 2))
        #expect(view.debugHoverPillOpacity == 0)

        // Hover '>' again, then switch to wider Page 1 -> stale hover pill at old next0 must be cleared
        view.handleMouseMoved(at: CGPoint(x: next0.midX, y: next0.midY))
        #expect(view.debugHoverPillOpacity == 1)
        let size1 = view.update(snapshot: CompositionSnapshot(preedit: nil, commitPreview: "黄淮海", page: page1), appearance: .default, animated: false)
        view.frame = CGRect(origin: .zero, size: size1)
        #expect(view.debugHoverPillOpacity == 0)
    }
}
