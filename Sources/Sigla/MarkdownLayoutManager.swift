import AppKit
import SiglaCore

struct CodeCardDecoration {
    let blockRange: NSRange
    let language: String
    let isUnclosed: Bool
}

struct QuoteDecoration {
    let blockRange: NSRange
    let depth: Int
}

struct HorizontalRuleDecoration {
    let blockRange: NSRange
}

struct ListMarkerDecoration {
    let kind: ListKind
    let indentLevel: Int
    let lineRange: NSRange
    let markerRange: NSRange
    let checkboxRange: NSRange?
    /// X offset relative to textContainerOrigin.x where bullet/checkbox/number should be drawn
    let gutterX: CGFloat
    /// Computed clickable rect (in textView coordinates) for task checkboxes
    var checkboxHitRect: NSRect = .zero
}

struct InlineCodeDecoration {
    let range: NSRange
}

struct TableDecoration {
    let blockRange: NSRange
    let data: TableBlockData
}

final class MarkdownLayoutManager: NSLayoutManager, NSLayoutManagerDelegate {
    var theme: SiglaTheme = .light
    var viewMode: ViewMode = .formatted
    var columnOriginX: CGFloat = 0
    var columnWidth: CGFloat = 700

    /// Sorted, non-overlapping UTF-16 ranges whose glyphs are set to `.null` (hidden) in Formatted mode.
    var hiddenRanges: [NSRange] = []

    var codeCards: [CodeCardDecoration] = []
    var quotes: [QuoteDecoration] = []
    var rules: [HorizontalRuleDecoration] = []
    var listMarkers: [ListMarkerDecoration] = []
    var inlineCodes: [InlineCodeDecoration] = []

    /// Active clickable checkbox hit rects keyed by checkbox range, updated during `drawBackground`.
    private var checkboxHitMap: [NSRange: (rect: NSRect, checked: Bool)] = [:]
    var checkboxHitTargets: [(rect: NSRect, checkboxRange: NSRange, currentlyChecked: Bool)] {
        checkboxHitMap.map { (rect: $0.value.rect, checkboxRange: $0.key, currentlyChecked: $0.value.checked) }
    }

    override init() {
        super.init()
        self.delegate = self
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        self.delegate = self
    }

    func setHiddenRanges(_ ranges: [NSRange]) {
        guard !ranges.isEmpty else {
            hiddenRanges = []
            return
        }
        let sorted = ranges
            .filter { $0.length > 0 }
            .sorted { $0.location < $1.location }
        var merged: [NSRange] = []
        for r in sorted {
            if let last = merged.last, r.location <= last.upperBound {
                let newEnd = max(last.upperBound, r.upperBound)
                merged[merged.count - 1] = NSRange(location: last.location, length: newEnd - last.location)
            } else {
                merged.append(r)
            }
        }
        hiddenRanges = merged
    }

    private func isCharacterHidden(_ charIndex: Int) -> Bool {
        guard viewMode == .formatted, !hiddenRanges.isEmpty else { return false }
        var lo = 0
        var hi = hiddenRanges.count - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            let r = hiddenRanges[mid]
            if charIndex < r.location {
                hi = mid - 1
            } else if charIndex >= r.upperBound {
                lo = mid + 1
            } else {
                return true
            }
        }
        return false
    }

    // MARK: - NSLayoutManagerDelegate

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
        properties props: UnsafePointer<NSLayoutManager.GlyphProperty>,
        characterIndexes charIndexes: UnsafePointer<Int>,
        font aFont: NSFont,
        forGlyphRange glyphRange: NSRange
    ) -> Int {
        let count = glyphRange.length
        guard count > 0, viewMode == .formatted, !hiddenRanges.isEmpty else {
            return 0
        }
        var modified = false
        var newProps: [NSLayoutManager.GlyphProperty]? = nil
        for i in 0..<count {
            let ci = charIndexes[i]
            if isCharacterHidden(ci) {
                if !modified {
                    modified = true
                    newProps = Array(UnsafeBufferPointer(start: props, count: count))
                }
                newProps?[i] = .null
            }
        }
        if modified, let finalProps = newProps {
            finalProps.withUnsafeBufferPointer { buf in
                guard let base = buf.baseAddress else { return }
                layoutManager.setGlyphs(glyphs, properties: base, characterIndexes: charIndexes, font: aFont, forGlyphRange: glyphRange)
            }
            return count
        }
        return 0
    }

    // MARK: - Custom Block & Inline Background Drawing

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        drawCustomBackgrounds(forGlyphRange: glyphsToShow, at: origin)
    }

    private func drawCustomBackgrounds(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        guard viewMode == .formatted, let textStorage = textStorage else {
            checkboxHitMap.removeAll()
            return
        }

        let charRange = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        let fullLen = textStorage.length

        // 1. Code block rounded cards + language badge (aligned to exact reading column edge)
        for card in codeCards {
            guard card.blockRange.upperBound > charRange.location, card.blockRange.location <= charRange.upperBound,
                  card.blockRange.upperBound <= fullLen else { continue }
            let gRange = glyphRange(forCharacterRange: card.blockRange, actualCharacterRange: nil)
            guard gRange.length > 0, let container = textContainer(forGlyphAt: gRange.location, effectiveRange: nil) else { continue }
            var minY = CGFloat.greatestFiniteMagnitude
            var maxY = CGFloat.leastNormalMagnitude
            enumerateLineFragments(forGlyphRange: gRange) { lfRect, _, _, _, _ in
                minY = min(minY, lfRect.minY)
                maxY = max(maxY, lfRect.maxY)
            }
            guard minY < maxY else { continue }
            let leftPad = container.lineFragmentPadding
            let cardW = max(120, container.size.width - leftPad * 2)
            let cardRect = NSRect(
                x: origin.x + leftPad,
                y: origin.y + minY - 2,
                width: cardW,
                height: max(36, maxY - minY + 4)
            )
            let path = NSBezierPath(roundedRect: cardRect, xRadius: 9, yRadius: 9)
            theme.codeBackground.setFill()
            path.fill()
            theme.hairline.setStroke()
            path.lineWidth = 1.0
            path.stroke()

            if !card.language.isEmpty {
                let badgeAttrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold),
                    .foregroundColor: theme.textSecondary.withAlphaComponent(0.85)
                ]
                let label = card.language.uppercased() as NSString
                let size = label.size(withAttributes: badgeAttrs)
                let labelPoint = NSPoint(x: cardRect.maxX - size.width - 13, y: cardRect.minY + 7)
                label.draw(at: labelPoint, withAttributes: badgeAttrs)
            }
        }

        // 2. Blockquote soft tint & left brass rail
        for q in quotes {
            guard q.blockRange.upperBound > charRange.location, q.blockRange.location <= charRange.upperBound,
                  q.blockRange.upperBound <= fullLen else { continue }
            let gRange = glyphRange(forCharacterRange: q.blockRange, actualCharacterRange: nil)
            guard gRange.length > 0, let container = textContainer(forGlyphAt: gRange.location, effectiveRange: nil) else { continue }
            var minY = CGFloat.greatestFiniteMagnitude
            var maxY = CGFloat.leastNormalMagnitude
            enumerateLineFragments(forGlyphRange: gRange) { lfRect, _, _, _, _ in
                minY = min(minY, lfRect.minY)
                maxY = max(maxY, lfRect.maxY)
            }
            guard minY < maxY else { continue }
            let leftPad = container.lineFragmentPadding
            let qWidth = max(100, container.size.width - leftPad * 2)
            let bgRect = NSRect(
                x: origin.x + leftPad,
                y: origin.y + minY - 2,
                width: qWidth,
                height: maxY - minY + 4
            )
            let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: 5, yRadius: 5)
            theme.blockquoteBackground.setFill()
            bgPath.fill()

            for level in 0..<q.depth {
                let barX = origin.x + leftPad + CGFloat(level) * 14
                let barRect = NSRect(x: barX, y: bgRect.minY + 2, width: 3.0, height: bgRect.height - 4)
                let barPath = NSBezierPath(roundedRect: barRect, xRadius: 1.5, yRadius: 1.5)
                theme.accent.withAlphaComponent(level == 0 ? 0.92 : 0.55).setFill()
                barPath.fill()
            }
        }

        // 3. Inline code rounded chips
        for code in inlineCodes {
            guard code.range.upperBound > charRange.location, code.range.location <= charRange.upperBound,
                  code.range.upperBound <= fullLen else { continue }
            let gRange = glyphRange(forCharacterRange: code.range, actualCharacterRange: nil)
            guard gRange.length > 0, let container = textContainer(forGlyphAt: gRange.location, effectiveRange: nil) else { continue }
            enumerateEnclosingRects(forGlyphRange: gRange, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container) { rect, _ in
                let chip = rect.insetBy(dx: -3.0, dy: -0.6)
                let path = NSBezierPath(roundedRect: chip.offsetBy(dx: origin.x, dy: origin.y), xRadius: 4.2, yRadius: 4.2)
                self.theme.codeBackground.setFill()
                path.fill()
                self.theme.hairline.withAlphaComponent(0.45).setStroke()
                path.lineWidth = 0.6
                path.stroke()
            }
        }

        // 4. Horizontal rules (anchor on upperBound newline so hidden `---` never snaps to prior line)
        for rule in rules {
            guard rule.blockRange.upperBound >= charRange.location, rule.blockRange.location <= charRange.upperBound,
                  fullLen > 0 else { continue }
            let anchorChar = min(rule.blockRange.upperBound, fullLen - 1)
            let gIdx = glyphIndexForCharacter(at: anchorChar)
            guard gIdx < numberOfGlyphs, let container = textContainer(forGlyphAt: gIdx, effectiveRange: nil) else { continue }
            let lfRect = lineFragmentRect(forGlyphAt: gIdx, effectiveRange: nil)
            let y = round(origin.y + lfRect.midY) + 0.5
            let startX = origin.x + container.lineFragmentPadding
            let endX = origin.x + container.size.width - container.lineFragmentPadding
            let path = NSBezierPath()
            path.move(to: NSPoint(x: startX, y: y))
            path.line(to: NSPoint(x: endX, y: y))
            theme.hairline.setStroke()
            path.lineWidth = 1.15
            path.stroke()
        }

        // 5. List bullets, ordered numerals, and interactive checkboxes
        // Anchor on first NON-hidden character after marker/checkbox (or line's `\n` if empty) so glyphs never map to the prior line!
        let activeRanges = Set(listMarkers.compactMap(\.checkboxRange))
        checkboxHitMap = checkboxHitMap.filter { activeRanges.contains($0.key) }
        for item in listMarkers {
            guard item.lineRange.upperBound >= charRange.location, item.lineRange.location <= charRange.upperBound,
                  fullLen > 0 else { continue }
            let contentStart = (item.checkboxRange ?? item.markerRange).upperBound
            var anchorChar = min(contentStart, fullLen - 1)
            while anchorChar < item.lineRange.upperBound && isCharacterHidden(anchorChar) {
                anchorChar += 1
            }
            anchorChar = min(anchorChar, fullLen - 1)
            let gIdx = glyphIndexForCharacter(at: anchorChar)
            guard gIdx < numberOfGlyphs, let container = textContainer(forGlyphAt: gIdx, effectiveRange: nil) else { continue }
            let lfRect = lineFragmentUsedRect(forGlyphAt: gIdx, effectiveRange: nil)
            let lineTop = origin.y + lfRect.minY
            // Align vertically with optical cap/x-height center of the first text line
            let centerY = lineTop + min(11.0, lfRect.height * 0.44)
            let x = origin.x + container.lineFragmentPadding + item.gutterX

            switch item.kind {
            case .bullet:
                let r: CGFloat = item.indentLevel == 0 ? 2.8 : 2.5
                let dotRect = NSRect(x: x - r, y: centerY - r, width: r * 2, height: r * 2)
                let dot = NSBezierPath(ovalIn: dotRect)
                if item.indentLevel % 2 == 0 {
                    theme.accent.withAlphaComponent(0.9).setFill()
                    dot.fill()
                } else {
                    theme.textSecondary.setStroke()
                    dot.lineWidth = 1.25
                    dot.stroke()
                }

            case .ordered(let number):
                let str = "\(number)." as NSString
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 13.5, weight: .medium),
                    .foregroundColor: theme.textSecondary
                ]
                let size = str.size(withAttributes: attrs)
                str.draw(at: NSPoint(x: x - size.width + 6, y: centerY - size.height / 2 - 0.5), withAttributes: attrs)

            case .task(let checked):
                let boxSize: CGFloat = 14.5
                let boxRect = NSRect(x: x - boxSize / 2, y: centerY - boxSize / 2, width: boxSize, height: boxSize)
                let boxPath = NSBezierPath(roundedRect: boxRect, xRadius: 3.8, yRadius: 3.8)
                if checked {
                    theme.accent.setFill()
                    boxPath.fill()
                    let check = NSBezierPath()
                    check.move(to: NSPoint(x: boxRect.minX + 3.4, y: boxRect.midY + 0.1))
                    check.line(to: NSPoint(x: boxRect.minX + 6.0, y: boxRect.minY + 10.6))
                    check.line(to: NSPoint(x: boxRect.maxX - 3.2, y: boxRect.minY + 4.3))
                    NSColor.white.setStroke()
                    check.lineWidth = 1.75
                    check.lineCapStyle = .round
                    check.lineJoinStyle = .round
                    check.stroke()
                } else {
                    theme.canvasBackground.setFill()
                    boxPath.fill()
                    theme.textSecondary.withAlphaComponent(0.65).setStroke()
                    boxPath.lineWidth = 1.35
                    boxPath.stroke()
                }
                if let cbRange = item.checkboxRange {
                    checkboxHitMap[cbRange] = (rect: boxRect.insetBy(dx: -4, dy: -4), checked: checked)
                }
            }
        }
    }
}
