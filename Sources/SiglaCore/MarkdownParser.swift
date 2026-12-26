import Foundation

public enum TableAlignment: Equatable, Sendable {
    case left
    case center
    case right
}

public enum ListKind: Equatable, Sendable {
    case bullet
    case ordered(number: Int)
    case task(checked: Bool)
}

public enum InlineSpanKind: Equatable, Sendable {
    case bold
    case italic
    case boldItalic
    case strikethrough
    case inlineCode
    case link(url: String)
    case autolink(url: String)
    case image(alt: String, url: String)
}

public struct InlineSpan: Equatable, Sendable {
    public let kind: InlineSpanKind
    /// Full UTF-16 range including delimiters (e.g. `**hello**` or `[label](url)`)
    public let fullRange: NSRange
    /// Inner visible content range (e.g. `hello` or `label`)
    public let contentRange: NSRange
    /// Syntax marker UTF-16 ranges to hide in Formatted mode / dim in Textual mode
    public let markerRanges: [NSRange]
}

public struct TableCell: Equatable, Sendable {
    public let text: String
    public let range: NSRange
    public let alignment: TableAlignment
}

public struct TableRow: Equatable, Sendable {
    public let cells: [TableCell]
    public let range: NSRange
}

public struct TableBlockData: Equatable, Sendable {
    public let alignments: [TableAlignment]
    public let header: TableRow
    public let separatorRange: NSRange
    public let rows: [TableRow]
}

public enum BlockKind: Equatable, Sendable {
    case heading(level: Int)
    case paragraph
    case blockquote(depth: Int)
    case listItem(kind: ListKind, indentLevel: Int, markerRange: NSRange, checkboxRange: NSRange?)
    case codeBlock(language: String, openFenceRange: NSRange, closeFenceRange: NSRange?, contentRange: NSRange)
    case horizontalRule
    case table(TableBlockData)
    case blank
}

public struct MarkdownBlock: Equatable, Sendable {
    public let kind: BlockKind
    /// Full UTF-16 range of the block in source text (excluding trailing newline for single-line blocks, full span for multi-line)
    public let range: NSRange
    /// Leading syntax markers to hide in Formatted mode (e.g. `# `, `> `, `- `, `---` hidden when custom drawn)
    public let markerRanges: [NSRange]
    /// Inline spans (only computed for prose blocks: heading, paragraph, blockquote, listItem)
    public let inlines: [InlineSpan]
}

public struct ParsedMarkdownDocument: Equatable, Sendable {
    public let blocks: [MarkdownBlock]
    public let source: String
}

public struct MarkdownParser: Sendable {
    public init() {}

    public func parse(_ source: String) -> ParsedMarkdownDocument {
        let ns = source as NSString
        let totalLength = ns.length
        guard totalLength > 0 else {
            return ParsedMarkdownDocument(blocks: [], source: source)
        }

        // Split into lines keeping exact UTF-16 ranges (content without newline, and full including newline).
        struct LineInfo {
            let text: String
            let contentRange: NSRange
            let fullRange: NSRange
        }

        var lines: [LineInfo] = []
        var cursor = 0
        while cursor < totalLength {
            var lineStart = 0
            var lineEnd = 0
            var contentsEnd = 0
            ns.getLineStart(&lineStart, end: &lineEnd, contentsEnd: &contentsEnd, for: NSRange(location: cursor, length: 0))
            let contentRange = NSRange(location: lineStart, length: contentsEnd - lineStart)
            let fullRange = NSRange(location: lineStart, length: lineEnd - lineStart)
            lines.append(LineInfo(
                text: ns.substring(with: contentRange),
                contentRange: contentRange,
                fullRange: fullRange
            ))
            if lineEnd <= cursor { break }
            cursor = lineEnd
        }

        var blocks: [MarkdownBlock] = []
        var i = 0

        while i < lines.count {
            let line = lines[i]
            let text = line.text
            let trimmed = text.trimmingCharacters(in: .whitespaces)

            // 1. Blank line
            if trimmed.isEmpty {
                blocks.append(MarkdownBlock(kind: .blank, range: line.contentRange, markerRanges: [], inlines: []))
                i += 1
                continue
            }

            // 2. Fenced code block (``` or ~~~)
            if let fence = matchCodeFenceOpen(text) {
                let openFenceRange = line.contentRange
                let startIdx = i
                var closeIdx: Int? = nil
                var j = i + 1
                while j < lines.count {
                    if matchCodeFenceClose(lines[j].text, fenceChar: fence.char, minLength: fence.length) {
                        closeIdx = j
                        break
                    }
                    j += 1
                }
                let endIdx = closeIdx ?? (lines.count - 1)
                let blockEnd = lines[endIdx].contentRange.upperBound
                let blockRange = NSRange(location: lines[startIdx].contentRange.location, length: blockEnd - lines[startIdx].contentRange.location)
                let closeFenceRange = closeIdx.map { lines[$0].contentRange }

                let contentStart = lines[startIdx].fullRange.upperBound
                let contentEnd: Int
                if let c = closeIdx {
                    contentEnd = lines[c].contentRange.location
                } else {
                    contentEnd = lines[endIdx].contentRange.upperBound
                }
                let codeContentRange = contentEnd >= contentStart
                    ? NSRange(location: contentStart, length: contentEnd - contentStart)
                    : NSRange(location: blockEnd, length: 0)

                var markers: [NSRange] = [openFenceRange]
                if let closeFenceRange {
                    markers.append(closeFenceRange)
                }
                blocks.append(MarkdownBlock(
                    kind: .codeBlock(
                        language: fence.language,
                        openFenceRange: openFenceRange,
                        closeFenceRange: closeFenceRange,
                        contentRange: codeContentRange
                    ),
                    range: blockRange,
                    markerRanges: markers,
                    inlines: []
                ))
                i = endIdx + 1
                continue
            }

            // 3. ATX Heading (# .. ######)
            if let heading = matchHeading(text, lineOffset: line.contentRange.location) {
                let contentStart = heading.markerRange.upperBound
                let contentLen = max(0, line.contentRange.upperBound - contentStart)
                let inlines = parseInlines(in: ns, range: NSRange(location: contentStart, length: contentLen))
                blocks.append(MarkdownBlock(
                    kind: .heading(level: heading.level),
                    range: line.contentRange,
                    markerRanges: [heading.markerRange] + heading.trailingHashes,
                    inlines: inlines
                ))
                i += 1
                continue
            }

            // 4. Horizontal rule (---, ***, ___)
            if isHorizontalRule(trimmed) {
                blocks.append(MarkdownBlock(
                    kind: .horizontalRule,
                    range: line.contentRange,
                    markerRanges: [line.contentRange],
                    inlines: []
                ))
                i += 1
                continue
            }

            // 5. GFM Table (header row + separator row)
            if i + 1 < lines.count,
               let alignments = parseTableSeparator(lines[i + 1].text),
               let headerCells = parseTableRowCells(line.text, lineOffset: line.contentRange.location, alignments: alignments),
               headerCells.count == alignments.count {
                let headerRow = TableRow(cells: headerCells, range: line.contentRange)
                let separatorRange = lines[i + 1].contentRange
                var bodyRows: [TableRow] = []
                var j = i + 2
                while j < lines.count {
                    let rowLine = lines[j]
                    let rowTrimmed = rowLine.text.trimmingCharacters(in: .whitespaces)
                    if rowTrimmed.isEmpty || !rowTrimmed.contains("|") {
                        break
                    }
                    if let cells = parseTableRowCells(rowLine.text, lineOffset: rowLine.contentRange.location, alignments: alignments) {
                        bodyRows.append(TableRow(cells: cells, range: rowLine.contentRange))
                        j += 1
                    } else {
                        break
                    }
                }
                let endLine = lines[j - 1]
                let tableRange = NSRange(location: line.contentRange.location, length: endLine.contentRange.upperBound - line.contentRange.location)
                let data = TableBlockData(alignments: alignments, header: headerRow, separatorRange: separatorRange, rows: bodyRows)
                blocks.append(MarkdownBlock(kind: .table(data), range: tableRange, markerRanges: [], inlines: []))
                i = j
                continue
            }

            // 6. Blockquote (> ...)
            if let quote = matchBlockquote(text, lineOffset: line.contentRange.location) {
                let contentStart = quote.markerRange.upperBound
                let contentLen = max(0, line.contentRange.upperBound - contentStart)
                let inlines = parseInlines(in: ns, range: NSRange(location: contentStart, length: contentLen))
                blocks.append(MarkdownBlock(
                    kind: .blockquote(depth: quote.depth),
                    range: line.contentRange,
                    markerRanges: [quote.markerRange],
                    inlines: inlines
                ))
                i += 1
                continue
            }

            // 7. List item (task, bullet, ordered)
            if let item = matchListItem(text, lineOffset: line.contentRange.location) {
                let contentStart = (item.checkboxRange ?? item.markerRange).upperBound
                let contentLen = max(0, line.contentRange.upperBound - contentStart)
                let inlines = parseInlines(in: ns, range: NSRange(location: contentStart, length: contentLen))
                var markers = [item.markerRange]
                if let cb = item.checkboxRange {
                    markers.append(cb)
                }
                blocks.append(MarkdownBlock(
                    kind: .listItem(
                        kind: item.kind,
                        indentLevel: item.indentLevel,
                        markerRange: item.markerRange,
                        checkboxRange: item.checkboxRange
                    ),
                    range: line.contentRange,
                    markerRanges: markers,
                    inlines: inlines
                ))
                i += 1
                continue
            }

            // 8. Paragraph line
            let inlines = parseInlines(in: ns, range: line.contentRange)
            blocks.append(MarkdownBlock(kind: .paragraph, range: line.contentRange, markerRanges: [], inlines: inlines))
            i += 1
        }

        return ParsedMarkdownDocument(blocks: blocks, source: source)
    }

    // MARK: - Block Matchers

    private func matchCodeFenceOpen(_ line: String) -> (char: Character, length: Int, language: String)? {
        let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
        let leadingSpaces = line.prefix(while: { $0 == " " }).count
        guard leadingSpaces <= 3, let first = trimmed.first, (first == "`" || first == "~") else { return nil }
        let fenceRun = trimmed.prefix(while: { $0 == first })
        guard fenceRun.count >= 3 else { return nil }
        let rest = trimmed.dropFirst(fenceRun.count).trimmingCharacters(in: .whitespaces)
        if first == "`" && rest.contains("`") { return nil }
        let language = rest.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
        return (first, fenceRun.count, language.lowercased())
    }

    private func matchCodeFenceClose(_ line: String, fenceChar: Character, minLength: Int) -> Bool {
        let leadingSpaces = line.prefix(while: { $0 == " " }).count
        guard leadingSpaces <= 3 else { return false }
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= minLength, trimmed.allSatisfy({ $0 == fenceChar }) else { return false }
        return true
    }

    private func matchHeading(_ line: String, lineOffset: Int) -> (level: Int, markerRange: NSRange, trailingHashes: [NSRange])? {
        let ns = line as NSString
        var idx = 0
        while idx < ns.length && idx < 3 && ns.character(at: idx) == 32 { // space
            idx += 1
        }
        let hashStart = idx
        while idx < ns.length && ns.character(at: idx) == 35 { // '#'
            idx += 1
        }
        let level = idx - hashStart
        guard level >= 1 && level <= 6 else { return nil }
        if idx < ns.length {
            let next = ns.character(at: idx)
            guard next == 32 || next == 9 else { return nil }
            idx += 1
            while idx < ns.length && (ns.character(at: idx) == 32 || ns.character(at: idx) == 9) {
                idx += 1
            }
        }
        let markerRange = NSRange(location: lineOffset, length: idx)

        // Optional closing hashes: e.g. "# Title #"
        var trailing: [NSRange] = []
        var end = ns.length
        while end > idx && (ns.character(at: end - 1) == 32 || ns.character(at: end - 1) == 9) {
            end -= 1
        }
        var tStart = end
        while tStart > idx && ns.character(at: tStart - 1) == 35 {
            tStart -= 1
        }
        if tStart < end && tStart > idx && (ns.character(at: tStart - 1) == 32 || ns.character(at: tStart - 1) == 9) {
            var spaceStart = tStart - 1
            while spaceStart > idx && (ns.character(at: spaceStart - 1) == 32 || ns.character(at: spaceStart - 1) == 9) {
                spaceStart -= 1
            }
            trailing.append(NSRange(location: lineOffset + spaceStart, length: ns.length - spaceStart))
        }
        return (level, markerRange, trailing)
    }

    private func isHorizontalRule(_ trimmed: String) -> Bool {
        guard trimmed.count >= 3 else { return false }
        let stripped = trimmed.filter { $0 != " " && $0 != "\t" }
        guard stripped.count >= 3, let first = stripped.first, (first == "-" || first == "*" || first == "_") else {
            return false
        }
        return stripped.allSatisfy { $0 == first }
    }

    private func matchBlockquote(_ line: String, lineOffset: Int) -> (depth: Int, markerRange: NSRange)? {
        let ns = line as NSString
        var idx = 0
        var depth = 0
        while idx < ns.length {
            let start = idx
            var spaces = 0
            while idx < ns.length && spaces < 3 && ns.character(at: idx) == 32 {
                idx += 1
                spaces += 1
            }
            if idx < ns.length && ns.character(at: idx) == 62 { // '>'
                depth += 1
                idx += 1
                if idx < ns.length && (ns.character(at: idx) == 32 || ns.character(at: idx) == 9) {
                    idx += 1
                }
            } else {
                idx = start
                break
            }
        }
        guard depth > 0 else { return nil }
        return (depth, NSRange(location: lineOffset, length: idx))
    }

    private func matchListItem(_ line: String, lineOffset: Int) -> (kind: ListKind, indentLevel: Int, markerRange: NSRange, checkboxRange: NSRange?)? {
        let ns = line as NSString
        var idx = 0
        var columnSpaces = 0
        while idx < ns.length {
            let ch = ns.character(at: idx)
            if ch == 32 {
                columnSpaces += 1
                idx += 1
            } else if ch == 9 {
                columnSpaces += 2
                idx += 1
            } else {
                break
            }
        }
        guard idx < ns.length else { return nil }
        let indentLevel = columnSpaces / 2
        let markerStart = idx
        let first = ns.character(at: idx)

        // Bullet: -, *, +
        if first == 45 || first == 42 || first == 43 {
            if idx + 1 < ns.length && (ns.character(at: idx + 1) == 32 || ns.character(at: idx + 1) == 9) {
                let markerEnd = idx + 2
                let markerRange = NSRange(location: lineOffset + markerStart, length: markerEnd - markerStart)
                // Check for task list checkbox: [ ] or [x] or [X] followed by space or end
                if markerEnd + 2 < ns.length,
                   ns.character(at: markerEnd) == 91, // '['
                   (ns.character(at: markerEnd + 1) == 32 || ns.character(at: markerEnd + 1) == 120 || ns.character(at: markerEnd + 1) == 88), // ' ', 'x', 'X'
                   ns.character(at: markerEnd + 2) == 93 { // ']'
                    let checked = ns.character(at: markerEnd + 1) != 32
                    var cbEnd = markerEnd + 3
                    if cbEnd < ns.length && ns.character(at: cbEnd) == 32 {
                        cbEnd += 1
                    } else if cbEnd < ns.length {
                        return (.bullet, indentLevel, markerRange, nil)
                    }
                    let checkboxRange = NSRange(location: lineOffset + markerEnd, length: cbEnd - markerEnd)
                    return (.task(checked: checked), indentLevel, markerRange, checkboxRange)
                }
                return (.bullet, indentLevel, markerRange, nil)
            }
        }

        // Ordered: digits followed by '.' or ')' and space
        var dIdx = idx
        while dIdx < ns.length && ns.character(at: dIdx) >= 48 && ns.character(at: dIdx) <= 57 && (dIdx - idx) < 9 {
            dIdx += 1
        }
        if dIdx > idx && dIdx + 1 < ns.length {
            let punct = ns.character(at: dIdx)
            let space = ns.character(at: dIdx + 1)
            if (punct == 46 || punct == 41) && (space == 32 || space == 9) {
                let numStr = ns.substring(with: NSRange(location: idx, length: dIdx - idx))
                let num = Int(numStr) ?? 1
                let markerRange = NSRange(location: lineOffset + markerStart, length: (dIdx + 2) - markerStart)
                return (.ordered(number: num), indentLevel, markerRange, nil)
            }
        }

        return nil
    }

    // MARK: - Table Helpers

    private func parseTableSeparator(_ line: String) -> [TableAlignment]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|") && trimmed.contains("-") else { return nil }
        let rawParts = splitPipeCells(trimmed)
        guard !rawParts.isEmpty else { return nil }
        var alignments: [TableAlignment] = []
        for part in rawParts {
            let cell = part.trimmingCharacters(in: .whitespaces)
            guard !cell.isEmpty else { return nil }
            let leftColon = cell.hasPrefix(":")
            let rightColon = cell.hasSuffix(":")
            let inner = cell
                .dropFirst(leftColon ? 1 : 0)
                .dropLast(rightColon ? 1 : 0)
            guard !inner.isEmpty && inner.allSatisfy({ $0 == "-" }) else { return nil }
            if leftColon && rightColon {
                alignments.append(.center)
            } else if rightColon {
                alignments.append(.right)
            } else {
                alignments.append(.left)
            }
        }
        return alignments
    }

    private func parseTableRowCells(_ line: String, lineOffset: Int, alignments: [TableAlignment]) -> [TableCell]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|") else { return nil }
        let raw = splitPipeCellsWithRanges(line)
        guard !raw.isEmpty else { return nil }
        var cells: [TableCell] = []
        let count = max(alignments.count, raw.count)
        for idx in 0..<count {
            let align = idx < alignments.count ? alignments[idx] : .left
            if idx < raw.count {
                let item = raw[idx]
                cells.append(TableCell(
                    text: item.text.replacingOccurrences(of: "\\|", with: "|"),
                    range: NSRange(location: lineOffset + item.range.location, length: item.range.length),
                    alignment: align
                ))
            } else {
                cells.append(TableCell(text: "", range: NSRange(location: lineOffset, length: 0), alignment: align))
            }
        }
        // Cap cells to alignment column count (standard GFM behavior)
        return Array(cells.prefix(alignments.count))
    }

    private func splitPipeCells(_ line: String) -> [String] {
        splitPipeCellsWithRanges(line).map(\.text)
    }

    private func splitPipeCellsWithRanges(_ line: String) -> [(text: String, range: NSRange)] {
        let ns = line as NSString
        var start = 0
        var end = ns.length
        while start < end && (ns.character(at: start) == 32 || ns.character(at: start) == 9) { start += 1 }
        while end > start && (ns.character(at: end - 1) == 32 || ns.character(at: end - 1) == 9) { end -= 1 }
        if start < end && ns.character(at: start) == 124 { start += 1 } // leading '|'
        if end > start && ns.character(at: end - 1) == 124 {
            // Check not escaped \|
            var backslashes = 0
            var k = end - 2
            while k >= start && ns.character(at: k) == 92 { backslashes += 1; k -= 1 }
            if backslashes % 2 == 0 { end -= 1 }
        }

        var result: [(String, NSRange)] = []
        var cellStart = start
        var idx = start
        while idx <= end {
            var isBoundary = (idx == end)
            if !isBoundary && ns.character(at: idx) == 124 {
                var backslashes = 0
                var k = idx - 1
                while k >= start && ns.character(at: k) == 92 { backslashes += 1; k -= 1 }
                isBoundary = (backslashes % 2 == 0)
            }
            if isBoundary {
                var cs = cellStart
                var ce = idx
                while cs < ce && (ns.character(at: cs) == 32 || ns.character(at: cs) == 9) { cs += 1 }
                while ce > cs && (ns.character(at: ce - 1) == 32 || ns.character(at: ce - 1) == 9) { ce -= 1 }
                let range = NSRange(location: cs, length: ce - cs)
                result.append((ns.substring(with: range), range))
                cellStart = idx + 1
            }
            idx += 1
        }
        return result
    }

    // MARK: - Inline Parser (Exact UTF-16 Ranges)

    public func parseInlines(in ns: NSString, range: NSRange) -> [InlineSpan] {
        guard range.length > 0 else { return [] }
        var spans: [InlineSpan] = []
        var idx = range.location
        let end = range.upperBound

        while idx < end {
            let ch = ns.character(at: idx)

            // Backslash escape
            if ch == 92 && idx + 1 < end { // '\'
                idx += 2
                continue
            }

            // Inline code: `...` or ``...``
            if ch == 96 { // '`'
                var tickCount = 0
                while idx + tickCount < end && ns.character(at: idx + tickCount) == 96 {
                    tickCount += 1
                }
                let contentStart = idx + tickCount
                if let closeLoc = findClosingTicks(in: ns, count: tickCount, from: contentStart, limit: end) {
                    let fullRange = NSRange(location: idx, length: (closeLoc + tickCount) - idx)
                    let contentRange = NSRange(location: contentStart, length: closeLoc - contentStart)
                    spans.append(InlineSpan(
                        kind: .inlineCode,
                        fullRange: fullRange,
                        contentRange: contentRange,
                        markerRanges: [
                            NSRange(location: idx, length: tickCount),
                            NSRange(location: closeLoc, length: tickCount)
                        ]
                    ))
                    idx = closeLoc + tickCount
                    continue
                }
                idx += tickCount
                continue
            }

            // Image: ![alt](url)
            if ch == 33 && idx + 1 < end && ns.character(at: idx + 1) == 91 { // '!['
                if let link = matchLinkOrImage(in: ns, bracketOpen: idx + 1, limit: end) {
                    let fullRange = NSRange(location: idx, length: link.closeParen + 1 - idx)
                    let alt = ns.substring(with: link.labelRange)
                    let url = ns.substring(with: link.urlRange)
                    spans.append(InlineSpan(
                        kind: .image(alt: alt, url: url),
                        fullRange: fullRange,
                        contentRange: link.labelRange,
                        markerRanges: [
                            NSRange(location: idx, length: 2),
                            NSRange(location: link.labelRange.upperBound, length: link.closeParen + 1 - link.labelRange.upperBound)
                        ]
                    ))
                    idx = link.closeParen + 1
                    continue
                }
            }

            // Link: [label](url)
            if ch == 91 { // '['
                if let link = matchLinkOrImage(in: ns, bracketOpen: idx, limit: end) {
                    let fullRange = NSRange(location: idx, length: link.closeParen + 1 - idx)
                    let url = ns.substring(with: link.urlRange)
                    spans.append(InlineSpan(
                        kind: .link(url: url),
                        fullRange: fullRange,
                        contentRange: link.labelRange,
                        markerRanges: [
                            NSRange(location: idx, length: 1),
                            NSRange(location: link.labelRange.upperBound, length: link.closeParen + 1 - link.labelRange.upperBound)
                        ]
                    ))
                    // Also parse nested emphasis inside link label (e.g. [**bold**](url))
                    let nested = parseInlines(in: ns, range: link.labelRange)
                    spans.append(contentsOf: nested)
                    idx = link.closeParen + 1
                    continue
                }
            }

            // Bare autolink: https://... or http://...
            if ch == 104 { // 'h'
                let rem = NSRange(location: idx, length: end - idx)
                let slice = ns.substring(with: rem)
                if slice.hasPrefix("https://") || slice.hasPrefix("http://") {
                    var urlEnd = idx
                    while urlEnd < end {
                        let uc = ns.character(at: urlEnd)
                        if uc == 32 || uc == 9 || uc == 10 || uc == 13 || uc == 60 || uc == 62 || uc == 34 {
                            break
                        }
                        urlEnd += 1
                    }
                    // Strip trailing punctuation like period, comma, closing paren if unbalanced
                    while urlEnd > idx {
                        let last = ns.character(at: urlEnd - 1)
                        if last == 46 || last == 44 || last == 59 || last == 58 || last == 33 || last == 63 {
                            urlEnd -= 1
                        } else if last == 41 { // ')'
                            let candidate = ns.substring(with: NSRange(location: idx, length: urlEnd - idx))
                            if candidate.filter({ $0 == ")" }).count > candidate.filter({ $0 == "(" }).count {
                                urlEnd -= 1
                            } else {
                                break
                            }
                        } else {
                            break
                        }
                    }
                    let urlRange = NSRange(location: idx, length: urlEnd - idx)
                    if urlRange.length > 8 {
                        let url = ns.substring(with: urlRange)
                        spans.append(InlineSpan(
                            kind: .autolink(url: url),
                            fullRange: urlRange,
                            contentRange: urlRange,
                            markerRanges: []
                        ))
                        idx = urlEnd
                        continue
                    }
                }
            }

            // Strikethrough: ~~...~~
            if ch == 126 && idx + 1 < end && ns.character(at: idx + 1) == 126 { // '~~'
                if let closeLoc = findClosingDelimiter(in: ns, delimiter: "~~", from: idx + 2, limit: end) {
                    let contentRange = NSRange(location: idx + 2, length: closeLoc - (idx + 2))
                    if contentRange.length > 0 {
                        spans.append(InlineSpan(
                            kind: .strikethrough,
                            fullRange: NSRange(location: idx, length: (closeLoc + 2) - idx),
                            contentRange: contentRange,
                            markerRanges: [
                                NSRange(location: idx, length: 2),
                                NSRange(location: closeLoc, length: 2)
                            ]
                        ))
                        spans.append(contentsOf: parseInlines(in: ns, range: contentRange))
                        idx = closeLoc + 2
                        continue
                    }
                }
            }

            // Bold+Italic (*** or ___), Bold (** or __), Italic (* or _)
            if ch == 42 || ch == 95 { // '*' or '_'
                // Guard intra-word underscore like snake_case_var
                if ch == 95 && idx > range.location && isWordChar(ns.character(at: idx - 1)) {
                    idx += 1
                    continue
                }
                let delimStr = ch == 42 ? "*" : "_"
                var run = 0
                while idx + run < end && ns.character(at: idx + run) == ch {
                    run += 1
                }
                if run >= 3 {
                    let delim = String(repeating: delimStr, count: 3)
                    if let closeLoc = findClosingEmphasis(in: ns, char: ch, count: 3, from: idx + 3, limit: end) {
                        let contentRange = NSRange(location: idx + 3, length: closeLoc - (idx + 3))
                        if contentRange.length > 0 {
                            spans.append(InlineSpan(
                                kind: .boldItalic,
                                fullRange: NSRange(location: idx, length: (closeLoc + 3) - idx),
                                contentRange: contentRange,
                                markerRanges: [
                                    NSRange(location: idx, length: 3),
                                    NSRange(location: closeLoc, length: 3)
                                ]
                            ))
                            idx = closeLoc + 3
                            continue
                        }
                    }
                    _ = delim
                }
                if run >= 2 {
                    if let closeLoc = findClosingEmphasis(in: ns, char: ch, count: 2, from: idx + 2, limit: end) {
                        let contentRange = NSRange(location: idx + 2, length: closeLoc - (idx + 2))
                        if contentRange.length > 0 {
                            spans.append(InlineSpan(
                                kind: .bold,
                                fullRange: NSRange(location: idx, length: (closeLoc + 2) - idx),
                                contentRange: contentRange,
                                markerRanges: [
                                    NSRange(location: idx, length: 2),
                                    NSRange(location: closeLoc, length: 2)
                                ]
                            ))
                            spans.append(contentsOf: parseInlines(in: ns, range: contentRange))
                            idx = closeLoc + 2
                            continue
                        }
                    }
                }
                if run >= 1 {
                    if let closeLoc = findClosingEmphasis(in: ns, char: ch, count: 1, from: idx + 1, limit: end) {
                        let contentRange = NSRange(location: idx + 1, length: closeLoc - (idx + 1))
                        if contentRange.length > 0 {
                            spans.append(InlineSpan(
                                kind: .italic,
                                fullRange: NSRange(location: idx, length: (closeLoc + 1) - idx),
                                contentRange: contentRange,
                                markerRanges: [
                                    NSRange(location: idx, length: 1),
                                    NSRange(location: closeLoc, length: 1)
                                ]
                            ))
                            spans.append(contentsOf: parseInlines(in: ns, range: contentRange))
                            idx = closeLoc + 1
                            continue
                        }
                    }
                }
            }

            idx += 1
        }

        return spans
    }

    private func findClosingTicks(in ns: NSString, count: Int, from: Int, limit: Int) -> Int? {
        var idx = from
        while idx < limit {
            if ns.character(at: idx) == 96 {
                var run = 0
                while idx + run < limit && ns.character(at: idx + run) == 96 { run += 1 }
                if run == count { return idx }
                idx += run
                continue
            }
            idx += 1
        }
        return nil
    }

    private func findClosingDelimiter(in ns: NSString, delimiter: String, from: Int, limit: Int) -> Int? {
        let searchRange = NSRange(location: from, length: max(0, limit - from))
        let found = ns.range(of: delimiter, options: [], range: searchRange)
        guard found.location != NSNotFound else { return nil }
        return found.location
    }

    private func findClosingEmphasis(in ns: NSString, char: unichar, count: Int, from: Int, limit: Int) -> Int? {
        guard from < limit else { return nil }
        // Opening delimiter cannot be immediately followed by whitespace.
        if ns.character(at: from) == 32 || ns.character(at: from) == 9 { return nil }
        var idx = from
        while idx < limit {
            let c = ns.character(at: idx)
            if c == 92 && idx + 1 < limit { idx += 2; continue }
            if c == 96 { // skip inline code inside emphasis
                var t = 0
                while idx + t < limit && ns.character(at: idx + t) == 96 { t += 1 }
                if let close = findClosingTicks(in: ns, count: t, from: idx + t, limit: limit) {
                    idx = close + t
                    continue
                }
                idx += t
                continue
            }
            if c == char {
                var run = 0
                while idx + run < limit && ns.character(at: idx + run) == char { run += 1 }
                let prev = ns.character(at: idx - 1)
                let prevNotSpace = (prev != 32 && prev != 9)
                let nextIsNotWord = (idx + run >= limit) || !isWordChar(ns.character(at: idx + run))
                if run == count && prevNotSpace && (char == 42 || nextIsNotWord) {
                    return idx
                }
                // Allow closing a single/double delimiter inside a triple run if needed, otherwise skip
                if run > count && prevNotSpace && (char == 42 || nextIsNotWord) {
                    return idx + (run - count)
                }
                idx += run
                continue
            }
            idx += 1
        }
        return nil
    }

    private func matchLinkOrImage(in ns: NSString, bracketOpen: Int, limit: Int) -> (labelRange: NSRange, urlRange: NSRange, closeParen: Int)? {
        var idx = bracketOpen + 1
        var depth = 1
        while idx < limit {
            let ch = ns.character(at: idx)
            if ch == 92 && idx + 1 < limit { idx += 2; continue }
            if ch == 91 { depth += 1 }
            else if ch == 93 {
                depth -= 1
                if depth == 0 { break }
            }
            idx += 1
        }
        guard depth == 0, idx + 1 < limit, ns.character(at: idx + 1) == 40 else { return nil } // '('
        let labelRange = NSRange(location: bracketOpen + 1, length: idx - (bracketOpen + 1))
        var pIdx = idx + 2
        var pDepth = 1
        while pIdx < limit {
            let ch = ns.character(at: pIdx)
            if ch == 92 && pIdx + 1 < limit { pIdx += 2; continue }
            if ch == 40 { pDepth += 1 }
            else if ch == 41 {
                pDepth -= 1
                if pDepth == 0 { break }
            }
            pIdx += 1
        }
        guard pDepth == 0 else { return nil }
        let urlRange = NSRange(location: idx + 2, length: pIdx - (idx + 2))
        return (labelRange, urlRange, pIdx)
    }

    private func isWordChar(_ ch: unichar) -> Bool {
        if (ch >= 48 && ch <= 57) || (ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) {
            return true
        }
        return false
    }
}
