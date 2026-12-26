import Foundation

public struct MarkdownHTMLRenderer: Sendable {
    private let parser = MarkdownParser()

    public init() {}

    public func renderBodyHTML(_ markdown: String, forClipboard: Bool = false) -> String {
        let doc = parser.parse(markdown)
        let ns = markdown as NSString
        var out: [String] = []
        var i = 0

        while i < doc.blocks.count {
            let block = doc.blocks[i]
            switch block.kind {
            case .blank:
                i += 1
            case .heading(let level):
                let contentStart = (block.markerRanges.first?.upperBound) ?? block.range.location
                let contentEnd = block.markerRanges.dropFirst().first?.location ?? block.range.upperBound
                let sliceRange = NSRange(location: contentStart, length: max(0, contentEnd - contentStart))
                let inner = renderInlineHTML(ns, range: sliceRange)
                out.append("<h\(level)>\(inner)</h\(level)>")
                i += 1
            case .horizontalRule:
                out.append("<hr />")
                i += 1
            case .codeBlock(let language, _, _, let contentRange):
                let rawCode = contentRange.length > 0 ? ns.substring(with: contentRange) : ""
                let trimmedCode = rawCode.hasSuffix("\n") ? String(rawCode.dropLast()) : rawCode
                let langAttr = language.isEmpty ? "" : " class=\"language-\(escapeHTML(language))\""
                if forClipboard {
                    out.append("<pre><code\(langAttr)>\(escapeHTML(trimmedCode))</code></pre>")
                } else {
                    let label = language.isEmpty ? "" : "<div class=\"code-lang\">\(escapeHTML(language))</div>"
                    out.append("<div class=\"code-card\">\(label)<pre><code\(langAttr)>\(escapeHTML(trimmedCode))</code></pre></div>")
                }
                i += 1
            case .blockquote:
                var quoteLines: [String] = []
                while i < doc.blocks.count, case .blockquote = doc.blocks[i].kind {
                    let q = doc.blocks[i]
                    let start = q.markerRanges.first?.upperBound ?? q.range.location
                    let r = NSRange(location: start, length: max(0, q.range.upperBound - start))
                    quoteLines.append(renderInlineHTML(ns, range: r))
                    i += 1
                }
                out.append("<blockquote><p>\(quoteLines.joined(separator: "<br />\n"))</p></blockquote>")
            case .listItem(let kind, _, _, _):
                let isOrdered: Bool
                if case .ordered = kind { isOrdered = true } else { isOrdered = false }
                let tag = isOrdered ? "ol" : "ul"
                var items: [String] = []
                while i < doc.blocks.count, case .listItem(let itemKind, _, let markerRange, let cbRange) = doc.blocks[i].kind {
                    let sameType: Bool
                    switch (isOrdered, itemKind) {
                    case (true, .ordered): sameType = true
                    case (false, .bullet), (false, .task): sameType = true
                    default: sameType = false
                    }
                    if !sameType { break }
                    let start = (cbRange ?? markerRange).upperBound
                    let r = NSRange(location: start, length: max(0, doc.blocks[i].range.upperBound - start))
                    let inner = renderInlineHTML(ns, range: r)
                    if case .task(let checked) = itemKind {
                        if forClipboard {
                            let mark = checked ? "☑" : "☐"
                            let textHTML = checked ? "<del>\(inner)</del>" : inner
                            items.append("<li>\(mark) \(textHTML)</li>")
                        } else {
                            let attr = checked ? " checked" : ""
                            let cls = checked ? " class=\"task-item done\"" : " class=\"task-item\""
                            items.append("<li\(cls)><input type=\"checkbox\" disabled\(attr) /> \(inner)</li>")
                        }
                    } else {
                        items.append("<li>\(inner)</li>")
                    }
                    i += 1
                }
                out.append("<\(tag)>\n\(items.joined(separator: "\n"))\n</\(tag)>")
            case .table(let data):
                var t = "<table><thead><tr>"
                for cell in data.header.cells {
                    let align = alignCSS(cell.alignment)
                    t += "<th style=\"text-align:\(align)\">\(renderInlineHTML(ns, range: cell.range))</th>"
                }
                t += "</tr></thead><tbody>"
                for row in data.rows {
                    t += "<tr>"
                    for cell in row.cells {
                        let align = alignCSS(cell.alignment)
                        t += "<td style=\"text-align:\(align)\">\(renderInlineHTML(ns, range: cell.range))</td>"
                    }
                    t += "</tr>"
                }
                t += "</tbody></table>"
                out.append(t)
                i += 1
            case .paragraph:
                var paraLines: [String] = []
                while i < doc.blocks.count, case .paragraph = doc.blocks[i].kind {
                    paraLines.append(renderInlineHTML(ns, range: doc.blocks[i].range))
                    i += 1
                }
                out.append("<p>\(paraLines.joined(separator: "<br />\n"))</p>")
            }
        }
        return out.joined(separator: "\n")
    }

    /// Clean, style-free semantic HTML document designed for pasting into Substack, Google Docs, Gmail, Notion, and Word.
    public func renderClipboardHTML(_ markdown: String) -> String {
        let body = renderBodyHTML(markdown, forClipboard: true)
        return "<!DOCTYPE html><html><head><meta charset=\"utf-8\" /></head><body>\(body)</body></html>"
    }

    /// Expands a UTF-16 selection range in raw Markdown to capture adjacent hidden marker characters
    /// (such as `# `, `**`, `> `, `- `, `[`, `](url)`) on the same line when copying from Formatted view.
    public static func expandSelectionToMarkers(
        selectedRange: NSRange,
        hiddenRanges: [NSRange],
        source: String
    ) -> NSRange {
        let ns = source as NSString
        let documentLength = ns.length
        guard selectedRange.length > 0 else { return selectedRange }
        var start = selectedRange.location
        var end = min(documentLength, selectedRange.upperBound)
        let endsWithNewline = (end > start) && (ns.character(at: end - 1) == 10 || ns.character(at: end - 1) == 13)
        var changed = true
        while changed {
            changed = false
            for r in hiddenRanges {
                if r.length == 0 { continue }
                // Extend start backward if a hidden marker touches or overlaps `start`
                if r.location < start && r.upperBound >= start {
                    // Do not cross backward over a newline into the previous line's closing marker.
                    let slice = ns.substring(with: NSRange(location: r.location, length: start - r.location))
                    if !slice.contains("\n") && !slice.contains("\r") {
                        start = r.location
                        changed = true
                    }
                }
                // Extend end forward if a hidden marker touches or overlaps `end`
                if !endsWithNewline && r.location <= end && r.upperBound > end {
                    let slice = ns.substring(with: NSRange(location: end, length: min(documentLength, r.upperBound) - end))
                    if !slice.contains("\n") && !slice.contains("\r") {
                        end = min(documentLength, r.upperBound)
                        changed = true
                    }
                }
            }
        }
        return NSRange(location: max(0, start), length: max(0, end - start))
    }

    public func renderFullDocumentHTML(_ markdown: String, title: String = "Document", dark: Bool = false) -> String {
        let body = renderBodyHTML(markdown)
        let bg = dark ? "#151517" : "#FAF8F4"
        let fg = dark ? "#ECE9E2" : "#1C1B19"
        let muted = dark ? "#8C867D" : "#6F685E"
        let surface = dark ? "#1E1E22" : "#F1EDE4"
        let border = dark ? "#2C2B30" : "#E2DCD0"
        let accent = dark ? "#C99152" : "#9A6324"
        let link = dark ? "#6FA8DC" : "#1F5A8A"

        return """
        <!doctype html>
        <html lang="en">
        <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <title>\(escapeHTML(title))</title>
        <style>
          :root { color-scheme: \(dark ? "dark" : "light"); }
          * { box-sizing: border-box; }
          body {
            margin: 0;
            padding: 56px 28px 80px;
            background: \(bg);
            color: \(fg);
            font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif;
            font-size: 16px;
            line-height: 1.62;
            -webkit-font-smoothing: antialiased;
          }
          article {
            max-width: 720px;
            margin: 0 auto;
          }
          h1, h2, h3, h4, h5, h6 {
            font-family: "New York", Georgia, "Times New Roman", serif;
            font-weight: 600;
            line-height: 1.24;
            letter-spacing: -0.015em;
            margin: 1.55em 0 0.55em;
          }
          h1 { font-size: 2.15em; margin-top: 0.2em; }
          h2 { font-size: 1.58em; padding-bottom: 0.22em; border-bottom: 1px solid \(border); }
          h3 { font-size: 1.26em; }
          h4 { font-size: 1.08em; }
          p { margin: 0 0 1em; }
          a { color: \(link); text-decoration: none; border-bottom: 1px solid rgba(31,90,138,0.28); }
          a:hover { border-bottom-color: currentColor; }
          blockquote {
            margin: 1.2em 0;
            padding: 0.55em 1.1em;
            border-left: 3px solid \(accent);
            background: \(surface);
            border-radius: 0 8px 8px 0;
            font-family: "New York", Georgia, serif;
            font-style: italic;
            color: \(fg);
          }
          blockquote p { margin: 0; }
          code {
            font-family: "SF Mono", ui-monospace, Menlo, monospace;
            font-size: 0.87em;
            background: \(surface);
            padding: 0.14em 0.38em;
            border-radius: 5px;
          }
          .code-card {
            margin: 1.25em 0;
            background: \(surface);
            border: 1px solid \(border);
            border-radius: 10px;
            overflow: hidden;
          }
          .code-lang {
            padding: 6px 14px;
            font-family: "SF Mono", ui-monospace, Menlo, monospace;
            font-size: 11px;
            letter-spacing: 0.04em;
            text-transform: uppercase;
            color: \(muted);
            border-bottom: 1px solid \(border);
          }
          pre {
            margin: 0;
            padding: 14px 16px;
            overflow-x: auto;
          }
          pre code {
            background: none;
            padding: 0;
            border-radius: 0;
            font-size: 0.86em;
            line-height: 1.55;
          }
          ul, ol { margin: 0.5em 0 1.1em; padding-left: 1.55em; }
          li { margin: 0.32em 0; }
          li.task-item { list-style: none; margin-left: -1.35em; }
          li.task-item.done { color: \(muted); text-decoration: line-through; }
          hr { border: none; border-top: 1px solid \(border); margin: 1.9em 0; }
          table {
            width: 100%;
            border-collapse: separate;
            border-spacing: 0;
            margin: 1.3em 0;
            border: 1px solid \(border);
            border-radius: 9px;
            overflow: hidden;
            font-size: 0.93em;
          }
          th, td {
            padding: 9px 13px;
            border-bottom: 1px solid \(border);
          }
          th {
            background: \(surface);
            font-weight: 600;
          }
          tr:last-child td { border-bottom: none; }
          @media print {
            body { background: #FFFFFF; color: #1C1B19; padding: 0; }
            .code-card, blockquote, table { break-inside: avoid; }
          }
        </style>
        </head>
        <body>
        <article>
        \(body)
        </article>
        </body>
        </html>
        """
    }

    private func renderInlineHTML(_ ns: NSString, range: NSRange) -> String {
        guard range.length > 0 else { return "" }
        let spans = parser.parseInlines(in: ns, range: range)
            .sorted {
                if $0.fullRange.location != $1.fullRange.location {
                    return $0.fullRange.location < $1.fullRange.location
                }
                return $0.fullRange.length > $1.fullRange.length
            }

        var result = ""
        var cursor = range.location
        let end = range.upperBound

        for span in spans {
            if span.fullRange.location < cursor { continue }
            if span.fullRange.location > cursor {
                let plain = ns.substring(with: NSRange(location: cursor, length: span.fullRange.location - cursor))
                result += escapeHTML(plain)
            }
            switch span.kind {
            case .bold:
                result += "<strong>\(renderInlineHTML(ns, range: span.contentRange))</strong>"
            case .italic:
                result += "<em>\(renderInlineHTML(ns, range: span.contentRange))</em>"
            case .boldItalic:
                result += "<strong><em>\(renderInlineHTML(ns, range: span.contentRange))</em></strong>"
            case .strikethrough:
                result += "<del>\(renderInlineHTML(ns, range: span.contentRange))</del>"
            case .inlineCode:
                let code = ns.substring(with: span.contentRange)
                result += "<code>\(escapeHTML(code))</code>"
            case .link(let url):
                let safeURL = sanitizeURL(url)
                result += "<a href=\"\(escapeHTML(safeURL))\">\(renderInlineHTML(ns, range: span.contentRange))</a>"
            case .autolink(let url):
                let safeURL = sanitizeURL(url)
                result += "<a href=\"\(escapeHTML(safeURL))\">\(escapeHTML(url))</a>"
            case .image(let alt, let url):
                let safeURL = sanitizeURL(url)
                result += "<img src=\"\(escapeHTML(safeURL))\" alt=\"\(escapeHTML(alt))\" style=\"max-width:100%;border-radius:8px;\" />"
            }
            cursor = span.fullRange.upperBound
        }

        if cursor < end {
            result += escapeHTML(ns.substring(with: NSRange(location: cursor, length: end - cursor)))
        }
        return result
    }

    private func alignCSS(_ alignment: TableAlignment) -> String {
        switch alignment {
        case .left: return "left"
        case .center: return "center"
        case .right: return "right"
        }
    }

    private func sanitizeURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if lower.hasPrefix("https://") || lower.hasPrefix("http://") || lower.hasPrefix("mailto:") || lower.hasPrefix("#") {
            return trimmed
        }
        return "#"
    }

    private func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
