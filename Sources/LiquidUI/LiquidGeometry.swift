import CoreGraphics
import Foundation
import RimeEngine

/// Pure mathematical layout engine for Liquid Glass candidate geometry & screen placement.
/// Kept completely decoupled from `NSWindow` so every geometric invariant can be unit-tested.
public enum LiquidGeometry {
    public struct MeasuredCandidate: Sendable, Equatable {
        public let index: Int
        public let labelSize: CGSize
        public let textSize: CGSize
        public let commentSize: CGSize

        public init(index: Int, labelSize: CGSize, textSize: CGSize, commentSize: CGSize = .zero) {
            self.index = index
            self.labelSize = labelSize
            self.textSize = textSize
            self.commentSize = commentSize
        }
    }

    public struct CandidateItemLayout: Sendable, Equatable {
        public let index: Int
        public let frame: CGRect
        public let labelOrigin: CGPoint
        public let textOrigin: CGPoint
        public let commentOrigin: CGPoint?
    }

    public struct PanelLayout: Sendable, Equatable {
        public let panelSize: CGSize
        public let outerCornerRadius: CGFloat
        public let highlightCornerRadius: CGFloat
        public let preeditFrame: CGRect?
        public let dividerY: CGFloat?
        public let items: [CandidateItemLayout]
        public let pagingDividerRect: CGRect?
        public let prevPageRect: CGRect?
        public let nextPageRect: CGRect?
    }

    public static func computeLayout(
        candidates: [MeasuredCandidate],
        preeditSize: CGSize?,
        hasPreviousPage: Bool,
        hasNextPage: Bool,
        appearance: LiquidAppearance
    ) -> PanelLayout {
        switch appearance.layoutMode {
        case .horizontalCapsule:
            return computeHorizontalLayout(
                candidates: candidates,
                preeditSize: preeditSize,
                hasPreviousPage: hasPreviousPage,
                hasNextPage: hasNextPage,
                appearance: appearance
            )
        case .verticalCard:
            return computeVerticalLayout(
                candidates: candidates,
                preeditSize: preeditSize,
                hasPreviousPage: hasPreviousPage,
                hasNextPage: hasNextPage,
                appearance: appearance
            )
        }
    }

    private static func computeHorizontalLayout(
        candidates: [MeasuredCandidate],
        preeditSize: CGSize?,
        hasPreviousPage: Bool,
        hasNextPage: Bool,
        appearance: LiquidAppearance
    ) -> PanelLayout {
        let outerInset: CGFloat = 5.0
        let itemPadX: CGFloat = 10.0
        let itemPadY: CGFloat = 6.0
        let labelGap: CGFloat = 5.0
        let commentGap: CGFloat = 5.0
        let spacing = appearance.candidateSpacing
        let showPaging = appearance.showPagingIndicators && (hasPreviousPage || hasNextPage)

        let maxLineHeight = candidates.map { max($0.labelSize.height, $0.textSize.height, $0.commentSize.height) }.max() ?? 20.0
        let rowHeight = ceil(maxLineHeight + itemPadY * 2)

        let hasHeader = preeditSize != nil && !(preeditSize!.width <= 0)
        let headerHeight: CGFloat = hasHeader ? ceil(max(preeditSize!.height, 18.0) + 12.0) : 0.0
        let dividerHeight: CGFloat = hasHeader ? 1.0 : 0.0

        var cursorX = outerInset
        let rowOriginY = outerInset // AppKit flipped=false: bottom row is candidates

        var items: [CandidateItemLayout] = []
        items.reserveCapacity(candidates.count)

        for (offset, cand) in candidates.enumerated() {
            if offset > 0 { cursorX += spacing }

            let commentExtra = cand.commentSize.width > 0 ? (commentGap + cand.commentSize.width) : 0
            let itemWidth = ceil(itemPadX + cand.labelSize.width + labelGap + cand.textSize.width + commentExtra + itemPadX)
            let frame = CGRect(x: cursorX, y: rowOriginY, width: itemWidth, height: rowHeight)

            let labelX = frame.minX + itemPadX
            let labelY = frame.minY + floor((rowHeight - cand.labelSize.height) / 2)
            let textX = labelX + cand.labelSize.width + labelGap
            let textY = frame.minY + floor((rowHeight - cand.textSize.height) / 2)

            let commentOrigin: CGPoint?
            if cand.commentSize.width > 0 {
                let cx = textX + cand.textSize.width + commentGap
                let cy = frame.minY + floor((rowHeight - cand.commentSize.height) / 2)
                commentOrigin = CGPoint(x: cx, y: cy)
            } else {
                commentOrigin = nil
            }

            items.append(CandidateItemLayout(
                index: cand.index,
                frame: frame,
                labelOrigin: CGPoint(x: labelX, y: labelY),
                textOrigin: CGPoint(x: textX, y: textY),
                commentOrigin: commentOrigin
            ))

            cursorX += itemWidth
        }

        var pagingDividerRect: CGRect?
        var prevRect: CGRect?
        var nextRect: CGRect?
        if showPaging {
            // Generous optical breathing room: candidates -> 5pt -> 0.5pt divider -> 6.5pt -> ‹ -> 4pt -> › -> 5pt right arc clearance
            cursorX += 5.0
            let divH: CGFloat = min(14.0, rowHeight - 10.0)
            pagingDividerRect = CGRect(
                x: cursorX,
                y: rowOriginY + floor((rowHeight - divH) / 2.0),
                width: 0.5,
                height: divH
            )
            cursorX += 6.5

            let buttonSize: CGFloat = min(max(rowHeight - 6.0, 22.0), 25.0)
            let buttonY = rowOriginY + floor((rowHeight - buttonSize) / 2.0)
            let chevronGap: CGFloat = 4.0

            prevRect = CGRect(x: cursorX, y: buttonY, width: buttonSize, height: buttonSize)
            cursorX += buttonSize + chevronGap
            nextRect = CGRect(x: cursorX, y: buttonY, width: buttonSize, height: buttonSize)
            cursorX += buttonSize + 5.0
        }

        let candidatesTotalWidth = cursorX + outerInset
        let preeditRequiredWidth = hasHeader ? ceil(preeditSize!.width + 28.0) : 0.0
        let panelWidth = max(candidatesTotalWidth, preeditRequiredWidth, 88.0)
        let panelHeight = outerInset + rowHeight + dividerHeight + headerHeight + outerInset

        let preeditFrame: CGRect?
        let dividerY: CGFloat?
        if hasHeader {
            let divY = outerInset + rowHeight + 2.0
            dividerY = divY
            preeditFrame = CGRect(
                x: 14.0,
                y: divY + dividerHeight + floor((headerHeight - preeditSize!.height) / 2),
                width: panelWidth - 28.0,
                height: preeditSize!.height
            )
        } else {
            dividerY = nil
            preeditFrame = nil
        }

        // Exact concentric capsule math when single-row; harmonious rounded glass card when stacked with preedit
        let outerRadius: CGFloat
        let highlightRadius: CGFloat
        if hasHeader {
            outerRadius = 16.0
            highlightRadius = max(8.0, outerRadius - outerInset)
        } else {
            outerRadius = panelHeight / 2.0
            highlightRadius = max(8.0, outerRadius - outerInset)
        }

        return PanelLayout(
            panelSize: CGSize(width: panelWidth, height: panelHeight),
            outerCornerRadius: outerRadius,
            highlightCornerRadius: highlightRadius,
            preeditFrame: preeditFrame,
            dividerY: dividerY,
            items: items,
            pagingDividerRect: pagingDividerRect,
            prevPageRect: prevRect,
            nextPageRect: nextRect
        )
    }

    private static func computeVerticalLayout(
        candidates: [MeasuredCandidate],
        preeditSize: CGSize?,
        hasPreviousPage: Bool,
        hasNextPage: Bool,
        appearance: LiquidAppearance
    ) -> PanelLayout {
        let outerInset: CGFloat = 6.0
        let itemPadX: CGFloat = 11.0
        let itemPadY: CGFloat = 6.0
        let labelGap: CGFloat = 8.0
        let commentGap: CGFloat = 8.0
        let rowSpacing: CGFloat = max(2.0, min(appearance.candidateSpacing, 6.0))

        let maxLabelW = candidates.map(\.labelSize.width).max() ?? 10.0
        let maxContentW = candidates.map { cand -> CGFloat in
            let commentW = cand.commentSize.width > 0 ? (commentGap + cand.commentSize.width) : 0
            return itemPadX + maxLabelW + labelGap + cand.textSize.width + commentW + itemPadX
        }.max() ?? 120.0

        let showPaging = appearance.showPagingIndicators && (hasPreviousPage || hasNextPage)
        let footerHeight: CGFloat = showPaging ? 26.0 : 0.0
        let hasHeader = preeditSize != nil && !(preeditSize!.width <= 0)
        let headerHeight: CGFloat = hasHeader ? ceil(max(preeditSize!.height, 18.0) + 12.0) : 0.0
        let dividerHeight: CGFloat = hasHeader ? 1.0 : 0.0

        let preeditRequiredW = hasHeader ? ceil(preeditSize!.width + 28.0) : 0.0
        let panelWidth = ceil(max(maxContentW + outerInset * 2, preeditRequiredW, 180.0))
        let rowWidth = panelWidth - outerInset * 2

        let maxLineHeight = candidates.map { max($0.labelSize.height, $0.textSize.height, $0.commentSize.height) }.max() ?? 20.0
        let rowHeight = ceil(maxLineHeight + itemPadY * 2)

        let totalRowsHeight = candidates.isEmpty
            ? 0.0
            : CGFloat(candidates.count) * rowHeight + CGFloat(max(0, candidates.count - 1)) * rowSpacing

        let panelHeight = outerInset + footerHeight + totalRowsHeight + dividerHeight + headerHeight + outerInset

        // In AppKit's bottom-left coordinate system, index 0 sits at the top of the candidate stack
        let topOfCandidates = outerInset + footerHeight + totalRowsHeight
        var items: [CandidateItemLayout] = []
        items.reserveCapacity(candidates.count)

        for (offset, cand) in candidates.enumerated() {
            let rowY = topOfCandidates - CGFloat(offset + 1) * rowHeight - CGFloat(offset) * rowSpacing
            let frame = CGRect(x: outerInset, y: rowY, width: rowWidth, height: rowHeight)

            let labelX = frame.minX + itemPadX
            let labelY = frame.minY + floor((rowHeight - cand.labelSize.height) / 2)
            let textX = labelX + maxLabelW + labelGap
            let textY = frame.minY + floor((rowHeight - cand.textSize.height) / 2)

            let commentOrigin: CGPoint?
            if cand.commentSize.width > 0 {
                let cx = textX + cand.textSize.width + commentGap
                let cy = frame.minY + floor((rowHeight - cand.commentSize.height) / 2)
                commentOrigin = CGPoint(x: cx, y: cy)
            } else {
                commentOrigin = nil
            }

            items.append(CandidateItemLayout(
                index: cand.index,
                frame: frame,
                labelOrigin: CGPoint(x: labelX, y: labelY),
                textOrigin: CGPoint(x: textX, y: textY),
                commentOrigin: commentOrigin
            ))
        }

        let prevRect: CGRect?
        let nextRect: CGRect?
        if showPaging {
            let w: CGFloat = 24.0
            let h: CGFloat = 22.0
            let y = outerInset + 2.0
            let rightMargin: CGFloat = 8.0
            let gap: CGFloat = 6.0
            nextRect = CGRect(x: panelWidth - rightMargin - w, y: y, width: w, height: h)
            prevRect = CGRect(x: panelWidth - rightMargin - w * 2 - gap, y: y, width: w, height: h)
        } else {
            prevRect = nil
            nextRect = nil
        }

        let preeditFrame: CGRect?
        let dividerY: CGFloat?
        if hasHeader {
            let divY = topOfCandidates + 2.0
            dividerY = divY
            preeditFrame = CGRect(
                x: 14.0,
                y: divY + dividerHeight + floor((headerHeight - preeditSize!.height) / 2),
                width: panelWidth - 28.0,
                height: preeditSize!.height
            )
        } else {
            dividerY = nil
            preeditFrame = nil
        }

        let outerRadius: CGFloat = 16.0
        let highlightRadius: CGFloat = outerRadius - outerInset // 10pt concentric

        return PanelLayout(
            panelSize: CGSize(width: panelWidth, height: panelHeight),
            outerCornerRadius: outerRadius,
            highlightCornerRadius: highlightRadius,
            preeditFrame: preeditFrame,
            dividerY: dividerY,
            items: items,
            pagingDividerRect: nil,
            prevPageRect: prevRect,
            nextPageRect: nextRect
        )
    }

    /// Compute the ideal screen frame for a candidate panel anchored to `caretRect`
    /// in AppKit global screen coordinates (origin at bottom-left of primary display).
    /// Places below the caret by default, flipping above when overflowing the bottom edge,
    /// and clamps cleanly inside `visibleFrame`.
    public static func placePanel(
        size: CGSize,
        caretRect: CGRect,
        visibleFrame: CGRect,
        gap: CGFloat = 8.0,
        margin: CGFloat = 10.0
    ) -> CGRect {
        let safeMinX = visibleFrame.minX + margin
        let safeMaxX = visibleFrame.maxX - margin
        let safeMinY = visibleFrame.minY + margin
        let safeMaxY = visibleFrame.maxY - margin

        // Prefer directly below the caret
        var originY = caretRect.minY - gap - size.height
        if originY < safeMinY {
            // Flip above the caret if insufficient space below
            let aboveY = caretRect.maxY + gap
            if aboveY + size.height <= safeMaxY {
                originY = aboveY
            } else {
                originY = max(safeMinY, min(originY, safeMaxY - size.height))
            }
        }

        var originX = caretRect.minX
        if originX + size.width > safeMaxX {
            originX = safeMaxX - size.width
        }
        if originX < safeMinX {
            originX = safeMinX
        }

        return CGRect(x: round(originX), y: round(originY), width: size.width, height: size.height)
    }
}
