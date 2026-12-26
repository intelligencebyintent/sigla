import AppKit
import SiglaCore

/// Crisp rendered GFM table overlay card displayed in Formatted mode when the caret is outside the table.
/// Clicking anywhere on the table switches focus into its raw Markdown source so editing works natively.
@MainActor
final class MarkdownTableOverlayView: NSView {
    let tableData: TableBlockData
    let theme: SiglaTheme
    let onClickToEdit: () -> Void

    private let parser = MarkdownParser()
    private var columnWidths: [CGFloat] = []
    private var rowHeights: [CGFloat] = []
    private let horizontalPadding: CGFloat = 14
    private let verticalPadding: CGFloat = 9
    private var isHovered = false
    private var trackingAreaRef: NSTrackingArea?

    init(tableData: TableBlockData, theme: SiglaTheme, width: CGFloat, onClickToEdit: @escaping () -> Void) {
        self.tableData = tableData
        self.theme = theme
        self.onClickToEdit = onClickToEdit
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 100))
        wantsLayer = true
        recomputeLayout(forWidth: width)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    override var isFlipped: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        onClickToEdit()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    func recomputeLayout(forWidth totalWidth: CGFloat) {
        let colCount = max(1, tableData.alignments.count)
        let usableWidth = max(180, totalWidth)

        // Measure intrinsic widths of each column
        var desired = Array(repeating: CGFloat(72), count: colCount)
        let allRows = [tableData.header] + tableData.rows
        for (rIdx, row) in allRows.enumerated() {
            let isHeader = (rIdx == 0)
            for cIdx in 0..<min(colCount, row.cells.count) {
                let attr = attributedCellText(row.cells[cIdx].text, isHeader: isHeader)
                let naturalW = ceil(attr.size().width) + horizontalPadding * 2 + 2
                desired[cIdx] = max(desired[cIdx], min(naturalW, 340))
            }
        }

        let sumDesired = desired.reduce(0, +)
        if sumDesired < usableWidth {
            let extra = (usableWidth - sumDesired) / CGFloat(colCount)
            columnWidths = desired.map { $0 + extra }
        } else {
            let scale = usableWidth / sumDesired
            columnWidths = desired.map { max(56, floor($0 * scale)) }
            // Fix rounding drift on last column
            let diff = usableWidth - columnWidths.reduce(0, +)
            columnWidths[colCount - 1] += diff
        }

        // Compute row heights with wrapping
        rowHeights = allRows.enumerated().map { rIdx, row in
            let isHeader = (rIdx == 0)
            var maxH: CGFloat = isHeader ? 20 : 18
            for cIdx in 0..<min(colCount, row.cells.count) {
                let attr = attributedCellText(row.cells[cIdx].text, isHeader: isHeader)
                let cellW = max(24, columnWidths[cIdx] - horizontalPadding * 2)
                let rect = attr.boundingRect(with: NSSize(width: cellW, height: 1000), options: [.usesLineFragmentOrigin, .usesFontLeading])
                maxH = max(maxH, ceil(rect.height))
            }
            return maxH + verticalPadding * 2
        }

        let totalHeight = rowHeights.reduce(0, +)
        setFrameSize(NSSize(width: usableWidth, height: max(40, totalHeight)))
    }

    override func draw(_ dirtyRect: NSRect) {
        let cardRect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: 9, yRadius: 9)

        NSGraphicsContext.saveGraphicsState()
        cardPath.addClip()

        // Base paper fill
        theme.canvasBackground.setFill()
        cardRect.fill()

        var y: CGFloat = 0
        let allRows = [tableData.header] + tableData.rows
        for (rIdx, row) in allRows.enumerated() {
            let h = rowHeights[rIdx]
            let rowRect = NSRect(x: 0, y: y, width: bounds.width, height: h)
            let isHeader = (rIdx == 0)

            if isHeader {
                theme.tableHeaderBackground.setFill()
                rowRect.fill()
            } else if rIdx % 2 == 0 {
                theme.tableStripeBackground.setFill()
                rowRect.fill()
            }

            var x: CGFloat = 0
            for cIdx in 0..<tableData.alignments.count {
                let w = columnWidths[cIdx]
                if cIdx < row.cells.count {
                    let cell = row.cells[cIdx]
                    let attr = attributedCellText(cell.text, isHeader: isHeader, alignment: cell.alignment)
                    let textRect = NSRect(
                        x: x + horizontalPadding,
                        y: y + verticalPadding,
                        width: max(12, w - horizontalPadding * 2),
                        height: max(12, h - verticalPadding * 2)
                    )
                    attr.draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
                }
                if cIdx > 0 {
                    let vx = round(x) + 0.5
                    let vLine = NSBezierPath()
                    vLine.move(to: NSPoint(x: vx, y: y))
                    vLine.line(to: NSPoint(x: vx, y: y + h))
                    theme.hairline.withAlphaComponent(0.55).setStroke()
                    vLine.lineWidth = 0.75
                    vLine.stroke()
                }
                x += w
            }

            if rIdx < allRows.count - 1 {
                let hy = round(y + h) - 0.5
                let hLine = NSBezierPath()
                hLine.move(to: NSPoint(x: 0, y: hy))
                hLine.line(to: NSPoint(x: bounds.width, y: hy))
                (isHeader ? theme.hairline : theme.hairline.withAlphaComponent(0.7)).setStroke()
                hLine.lineWidth = isHeader ? 1.0 : 0.75
                hLine.stroke()
            }

            y += h
        }

        NSGraphicsContext.restoreGraphicsState()

        // Outer hairline border
        (isHovered ? theme.accent.withAlphaComponent(0.65) : theme.hairline).setStroke()
        cardPath.lineWidth = isHovered ? 1.2 : 1.0
        cardPath.stroke()

        // Subtle "Edit table" pill on hover
        if isHovered {
            let label = "Click to edit" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10.5, weight: .medium),
                .foregroundColor: theme.textSecondary
            ]
            let sz = label.size(withAttributes: attrs)
            let pillRect = NSRect(x: bounds.width - sz.width - 20, y: 6, width: sz.width + 12, height: 18)
            let pill = NSBezierPath(roundedRect: pillRect, xRadius: 5, yRadius: 5)
            theme.canvasBackground.withAlphaComponent(0.95).setFill()
            pill.fill()
            theme.hairline.setStroke()
            pill.lineWidth = 0.75
            pill.stroke()
            label.draw(at: NSPoint(x: pillRect.minX + 6, y: pillRect.minY + 2), withAttributes: attrs)
        }
    }

    private func attributedCellText(_ raw: String, isHeader: Bool, alignment: TableAlignment = .left) -> NSAttributedString {
        let para = NSMutableParagraphStyle()
        para.lineSpacing = 2.0
        switch alignment {
        case .left: para.alignment = .left
        case .center: para.alignment = .center
        case .right: para.alignment = .right
        }
        let ns = raw as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        let spans = parser.parseInlines(in: ns, range: fullRange)
        let hidden = Set(spans.flatMap { span -> [Int] in
            span.markerRanges.flatMap { Array($0.location..<$0.upperBound) }
        })

        // Build clean attributed string omitting marker characters
        let result = NSMutableAttributedString()
        let styles: [(NSRange, InlineSpanKind)] = spans.map { ($0.contentRange, $0.kind) }
        for i in 0..<ns.length {
            if hidden.contains(i) { continue }
            var bold = isHeader
            var italic = false
            var strike = false
            var isCode = false
            var isLink = false
            for (r, kind) in styles where i >= r.location && i < r.upperBound {
                switch kind {
                case .bold: bold = true
                case .italic: italic = true
                case .boldItalic: bold = true; italic = true
                case .strikethrough: strike = true
                case .inlineCode: isCode = true
                case .link, .autolink: isLink = true
                case .image: break
                }
            }
            var attrs: [NSAttributedString.Key: Any] = [
                .paragraphStyle: para,
                .foregroundColor: isLink ? theme.link : theme.textPrimary
            ]
            if isCode {
                attrs[.font] = SiglaTheme.monoFont(size: 12.2, bold: bold)
                attrs[.backgroundColor] = theme.codeBackground
            } else {
                attrs[.font] = SiglaTheme.bodyFont(size: isHeader ? 13.5 : 13.8, bold: bold, italic: italic)
            }
            if strike {
                attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            }
            if isLink {
                attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            let ch = ns.substring(with: NSRange(location: i, length: 1))
            result.append(NSAttributedString(string: ch, attributes: attrs))
        }
        return result
    }
}
