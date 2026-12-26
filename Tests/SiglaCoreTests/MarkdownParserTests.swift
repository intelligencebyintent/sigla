import Testing
import Foundation
@testable import SiglaCore

@Test func parsesHeadingsAndMarkers() {
    let parser = MarkdownParser()
    let md = "# Hello World\n## Second **Bold**"
    let doc = parser.parse(md)
    #expect(doc.blocks.count == 2)
    guard case .heading(let l1) = doc.blocks[0].kind else {
        Issue.record("Expected H1")
        return
    }
    #expect(l1 == 1)
    let ns = md as NSString
    #expect(ns.substring(with: doc.blocks[0].markerRanges[0]) == "# ")

    guard case .heading(let l2) = doc.blocks[1].kind else {
        Issue.record("Expected H2")
        return
    }
    #expect(l2 == 2)
    #expect(doc.blocks[1].inlines.contains { $0.kind == .bold && ns.substring(with: $0.contentRange) == "Bold" })
}

@Test func parsesInlineFormattingAndLinks() {
    let parser = MarkdownParser()
    let md = "Use **bold**, *italic*, `code`, ~~old~~, and [OpenAI](https://openai.com)."
    let doc = parser.parse(md)
    let ns = md as NSString
    let spans = doc.blocks[0].inlines
    #expect(spans.contains { $0.kind == .bold && ns.substring(with: $0.contentRange) == "bold" })
    #expect(spans.contains { $0.kind == .italic && ns.substring(with: $0.contentRange) == "italic" })
    #expect(spans.contains { $0.kind == .inlineCode && ns.substring(with: $0.contentRange) == "code" })
    #expect(spans.contains { $0.kind == .strikethrough && ns.substring(with: $0.contentRange) == "old" })
    #expect(spans.contains {
        if case .link(let url) = $0.kind { return url == "https://openai.com" && ns.substring(with: $0.contentRange) == "OpenAI" }
        return false
    })
}

@Test func parsesListsAndCheckboxes() {
    let parser = MarkdownParser()
    let md = "- Item one\n- [ ] Todo\n- [x] Done\n1. First"
    let doc = parser.parse(md)
    #expect(doc.blocks.count == 4)
    if case .listItem(let k, _, _, _) = doc.blocks[0].kind { #expect(k == .bullet) } else { Issue.record("Expected bullet") }
    if case .listItem(let k, _, _, let cb) = doc.blocks[1].kind { #expect(k == .task(checked: false)); #expect(cb != nil) } else { Issue.record("Expected unchecked task") }
    if case .listItem(let k, _, _, let cb) = doc.blocks[2].kind { #expect(k == .task(checked: true)); #expect(cb != nil) } else { Issue.record("Expected checked task") }
    if case .listItem(let k, _, _, _) = doc.blocks[3].kind { #expect(k == .ordered(number: 1)) } else { Issue.record("Expected ordered") }
}

@Test func parsesCodeFenceAndTable() {
    let parser = MarkdownParser()
    let md = """
    ```swift
    let x = 42
    ```

    | Name | Role |
    | :--- | ---: |
    | Steve | Founder |
    """
    let doc = parser.parse(md)
    guard case .codeBlock(let lang, _, let close, _) = doc.blocks[0].kind else {
        Issue.record("Expected code block")
        return
    }
    #expect(lang == "swift")
    #expect(close != nil)

    let tableBlock = doc.blocks.first {
        if case .table = $0.kind { return true }
        return false
    }
    guard let tableBlock, case .table(let data) = tableBlock.kind else {
        Issue.record("Expected table block")
        return
    }
    #expect(data.alignments == [.left, .right])
    #expect(data.header.cells.map(\.text) == ["Name", "Role"])
    #expect(data.rows.count == 1)
    #expect(data.rows[0].cells.map(\.text) == ["Steve", "Founder"])
}

@Test func rendersHTMLSafely() {
    let renderer = MarkdownHTMLRenderer()
    let html = renderer.renderBodyHTML("# Title\n\nClick [here](javascript:alert(1)) & `x < 2`.")
    #expect(html.contains("<h1>Title</h1>"))
    #expect(html.contains("href=\"#\""))
    #expect(html.contains("&amp;"))
    #expect(html.contains("<code>x &lt; 2</code>"))
}

@Test func suggestsFilenameAndStats() {
    #expect(FilenameSuggester.suggestedFilename(for: "# Q1 Strategy / Notes: Draft\nBody") == "Q1 Strategy Notes Draft")
    #expect(FilenameSuggester.suggestedFilename(for: "   \n\n") == "Untitled")
    let stats = DocumentStats.compute(for: "One two three\nfour five")
    #expect(stats.words == 5)
    #expect(stats.lines == 2)
    #expect(stats.readingMinutes == 1)
    #expect(HotKeyDescriptor.defaultNewWindow.displayString == "⌃⌥M")
}

@Test func rendersCleanClipboardHTMLAndExpandsMarkers() {
    let renderer = MarkdownHTMLRenderer()
    let md = """
    # Headline

    - [x] Done task
    - [ ] Open task

    ```swift
    let a = 1
    ```
    """
    let html = renderer.renderClipboardHTML(md)
    #expect(html.contains("<h1>Headline</h1>"))
    #expect(html.contains("<li>☑ <del>Done task</del></li>"))
    #expect(html.contains("<li>☐ Open task</li>"))
    #expect(html.contains("<pre><code class=\"language-swift\">let a = 1</code></pre>"))
    #expect(!html.contains("code-card"))
    #expect(!html.contains("code-lang"))
    #expect(!html.contains("<style"))

    // Expand visible selection across hidden markers without leaking past newline
    let sample = "# Title\n**Bold** item"
    let ns = sample as NSString
    let hidden = [
        NSRange(location: 0, length: 2),   // "# "
        NSRange(location: 8, length: 2),   // "**"
        NSRange(location: 14, length: 2)   // "**"
    ]
    let boldSel = ns.range(of: "Bold")
    let boldExp = MarkdownHTMLRenderer.expandSelectionToMarkers(selectedRange: boldSel, hiddenRanges: hidden, source: sample)
    #expect(ns.substring(with: boldExp) == "**Bold**")

    let line1WithNL = NSRange(location: 0, length: 8) // "# Title\n"
    let line1Exp = MarkdownHTMLRenderer.expandSelectionToMarkers(selectedRange: line1WithNL, hiddenRanges: hidden, source: sample)
    #expect(ns.substring(with: line1Exp) == "# Title\n")
}
