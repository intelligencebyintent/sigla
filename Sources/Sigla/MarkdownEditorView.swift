import AppKit
import SiglaCore
import UniformTypeIdentifiers

@MainActor
protocol MarkdownEditorDelegate: AnyObject {
    func editorDidChangeText(_ text: String)
    func editorDidReceiveDroppedFile(_ url: URL)
    func editorDidToggleScrollPosition(isScrolled: Bool)
}

@MainActor
final class SiglaTextView: NSTextView {
    var fileDropHandler: ((URL) -> Void)?
    weak var checkboxLayoutManager: MarkdownLayoutManager?

    override func mouseDown(with event: NSEvent) {
        if let lm = checkboxLayoutManager, lm.viewMode == .formatted {
            let point = convert(event.locationInWindow, from: nil)
            for target in lm.checkboxHitTargets {
                if target.rect.contains(point) {
                    toggleCheckbox(at: target.checkboxRange, currentlyChecked: target.currentlyChecked)
                    return
                }
            }
        }
        super.mouseDown(with: event)
    }

    private func toggleCheckbox(at range: NSRange, currentlyChecked: Bool) {
        guard let ts = textStorage, range.upperBound <= ts.length else { return }
        let currentStr = (ts.string as NSString).substring(with: range)
        let trailingSpace = currentStr.hasSuffix(" ") ? " " : ""
        let replacement = (currentlyChecked ? "[ ]" : "[x]") + trailingSpace
        if shouldChangeText(in: range, replacementString: replacement) {
            ts.replaceCharacters(in: range, with: replacement)
            didChangeText()
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if hasMarkdownFile(in: sender.draggingPasteboard) {
            return .copy
        }
        return super.draggingEntered(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let url = extractMarkdownFile(from: sender.draggingPasteboard) {
            fileDropHandler?(url)
            return true
        }
        return super.performDragOperation(sender)
    }

    private func hasMarkdownFile(in pasteboard: NSPasteboard) -> Bool {
        extractMarkdownFile(from: pasteboard) != nil
    }

    private func extractMarkdownFile(from pasteboard: NSPasteboard) -> URL? {
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true
        ]) as? [URL] else { return nil }
        return urls.first { url in
            let ext = url.pathExtension.lowercased()
            return ext == "md" || ext == "markdown" || ext == "mdown" || ext == "txt"
        }
    }

    override func copy(_ sender: Any?) {
        guard let lm = checkboxLayoutManager, lm.viewMode == .formatted, let ts = textStorage else {
            super.copy(sender)
            return
        }
        let rawSel = selectedRange()
        guard rawSel.length > 0 else {
            super.copy(sender)
            return
        }
        let expanded = MarkdownHTMLRenderer.expandSelectionToMarkers(
            selectedRange: rawSel,
            hiddenRanges: lm.hiddenRanges,
            source: ts.string
        )
        let markdown = (ts.string as NSString).substring(with: expanded)
        Self.writeFormattedToPasteboard(markdown)
    }

    override func cut(_ sender: Any?) {
        guard let lm = checkboxLayoutManager, lm.viewMode == .formatted, let ts = textStorage else {
            super.cut(sender)
            return
        }
        let rawSel = selectedRange()
        guard rawSel.length > 0 else {
            super.cut(sender)
            return
        }
        let expanded = MarkdownHTMLRenderer.expandSelectionToMarkers(
            selectedRange: rawSel,
            hiddenRanges: lm.hiddenRanges,
            source: ts.string
        )
        let markdown = (ts.string as NSString).substring(with: expanded)
        Self.writeFormattedToPasteboard(markdown)
        if shouldChangeText(in: expanded, replacementString: "") {
            ts.replaceCharacters(in: expanded, with: "")
            didChangeText()
        }
    }

    static func writeFormattedToPasteboard(_ markdown: String, pasteboard: NSPasteboard = .general) {
        let renderer = MarkdownHTMLRenderer()
        let html = renderer.renderClipboardHTML(markdown)
        pasteboard.clearContents()

        var plainFallback = markdown
        if let htmlData = html.data(using: .utf8) {
            pasteboard.setData(htmlData, forType: .html)
            if let attr = try? NSAttributedString(
                data: htmlData,
                options: [
                    .documentType: NSAttributedString.DocumentType.html,
                    .characterEncoding: String.Encoding.utf8.rawValue
                ],
                documentAttributes: nil
            ) {
                if let rtfData = try? attr.data(
                    from: NSRange(location: 0, length: attr.length),
                    documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
                ) {
                    pasteboard.setData(rtfData, forType: .rtf)
                }
                let stripped = attr.string.trimmingCharacters(in: .newlines)
                if !stripped.isEmpty {
                    plainFallback = stripped
                }
            }
        }
        pasteboard.setString(plainFallback, forType: .string)
    }

    override func paste(_ sender: Any?) {
        // Always paste plain Markdown/text without dragging in stray external fonts/colors!
        pasteAsPlainText(sender)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
    }
}

@MainActor
final class MarkdownEditorView: NSView, NSTextViewDelegate {
    weak var delegate: MarkdownEditorDelegate?

    let scrollView: NSScrollView
    let textView: SiglaTextView
    let layoutManager: MarkdownLayoutManager
    let textStorage: NSTextStorage
    private let placeholderView: NSStackView
    private let placeholderTitle: NSTextField
    private let placeholderHint: NSTextField

    private let parser = MarkdownParser()
    private let highlighter = SyntaxHighlighter()
    private var tableOverlays: [MarkdownTableOverlayView] = []
    private var tableDecorations: [TableDecoration] = []

    private(set) var viewMode: ViewMode = .formatted
    private(set) var theme: SiglaTheme = .light
    private(set) var fontSizeOffset: CGFloat = 0
    var activeHotKeyHint: String = HotKeyDescriptor.defaultNewWindow.displayString {
        didSet { updatePlaceholderHint() }
    }

    private var isStyling = false
    private let maxReadingWidth: CGFloat = 720

    var text: String {
        get { textStorage.string }
        set {
            textStorage.replaceCharacters(in: NSRange(location: 0, length: textStorage.length), with: newValue)
            applyStylingAndLayout()
            updatePlaceholderVisibility()
        }
    }

    override init(frame frameRect: NSRect) {
        scrollView = NSScrollView(frame: frameRect)
        textStorage = NSTextStorage()
        layoutManager = MarkdownLayoutManager()
        let textContainer = NSTextContainer(size: NSSize(width: 720, height: CGFloat.greatestFiniteMagnitude))
        textContainer.widthTracksTextView = false
        textContainer.lineFragmentPadding = 6
        textStorage.addLayoutManager(layoutManager)
        layoutManager.addTextContainer(textContainer)

        textView = SiglaTextView(frame: NSRect(origin: .zero, size: frameRect.size), textContainer: textContainer)
        textView.checkboxLayoutManager = layoutManager

        placeholderTitle = NSTextField(labelWithString: "Start typing or paste Markdown…")
        placeholderHint = NSTextField(labelWithString: "")
        placeholderView = NSStackView(views: [placeholderTitle, placeholderHint])

        super.init(frame: frameRect)

        setupScrollView()
        setupTextView()
        setupPlaceholder()
        applyTheme(.light)
        applyStylingAndLayout()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    private func setupScrollView() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.borderType = .noBorder
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.documentView = textView

        addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScrollBoundsChanged),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
    }

    private func setupTextView() {
        textView.delegate = self
        textView.isRichText = false
        textView.isEditable = true
        textView.isSelectable = true
        textView.allowsUndo = true
        textView.usesFindPanel = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.minSize = NSSize(width: 200, height: 400)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.autoresizingMask = [.width]
        textView.drawsBackground = true
        textView.linkTextAttributes = [:]
        textView.registerForDraggedTypes([.fileURL])
        textView.fileDropHandler = { [weak self] url in
            self?.delegate?.editorDidReceiveDroppedFile(url)
        }
    }

    private func setupPlaceholder() {
        placeholderView.translatesAutoresizingMaskIntoConstraints = false
        placeholderView.orientation = .vertical
        placeholderView.alignment = .leading
        placeholderView.spacing = 6

        placeholderTitle.font = NSFont.systemFont(ofSize: 15.5, weight: .regular)
        placeholderTitle.isSelectable = false
        placeholderTitle.isEditable = false
        placeholderTitle.isBezeled = false
        placeholderTitle.drawsBackground = false

        placeholderHint.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        placeholderHint.isSelectable = false
        placeholderHint.isEditable = false
        placeholderHint.isBezeled = false
        placeholderHint.drawsBackground = false

        // Ensure clicks fall straight through to the text view!
        addSubview(placeholderView)
        placeholderView.setContentHuggingPriority(.defaultHigh, for: .vertical)
        updatePlaceholderHint()
        updatePlaceholderPosition()
    }

    private func updatePlaceholderHint() {
        placeholderHint.stringValue = "⌘E to toggle raw Markdown  ·  \(activeHotKeyHint) for a new sheet"
    }

    private func updatePlaceholderPosition() {
        let inset = textView.textContainerInset
        placeholderView.frame.origin = NSPoint(x: inset.width + 8, y: inset.height + 2)
        placeholderView.layoutSubtreeIfNeeded()
        // Wait: AppKit bottom-up y coordinates unless flipped! Use constraints or isFlipped.
    }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        if !placeholderView.isHidden && placeholderView.frame.contains(local) {
            return textView
        }
        return super.hitTest(point)
    }

    override func layout() {
        super.layout()
        updateTextInsetsAndMeasure()
        layoutTableOverlays()
    }

    private func updateTextInsetsAndMeasure() {
        let availW = bounds.width
        guard availW > 80 else { return }
        let sidePadding: CGFloat
        let targetColWidth: CGFloat
        if viewMode == .formatted {
            targetColWidth = min(maxReadingWidth, max(320, availW - 96))
            sidePadding = max(36, floor((availW - targetColWidth) / 2))
        } else {
            targetColWidth = min(780, max(320, availW - 88))
            sidePadding = max(32, floor((availW - targetColWidth) / 2))
        }
        textView.textContainerInset = NSSize(width: sidePadding, height: 34)
        textView.textContainer?.containerSize = NSSize(width: targetColWidth, height: CGFloat.greatestFiniteMagnitude)
        textView.minSize = NSSize(width: availW, height: bounds.height)
        layoutManager.columnOriginX = sidePadding
        layoutManager.columnWidth = targetColWidth

        placeholderTitle.font = viewMode == .formatted
            ? SiglaTheme.bodyFont(size: 15.5 + fontSizeOffset)
            : SiglaTheme.monoFont(size: 13.5 + fontSizeOffset)
        placeholderView.setFrameOrigin(NSPoint(x: sidePadding + 8, y: 34))
        placeholderView.setFrameSize(placeholderView.fittingSize)
    }

    @objc private func handleScrollBoundsChanged() {
        let scrolled = scrollView.contentView.bounds.origin.y > 6
        delegate?.editorDidToggleScrollPosition(isScrolled: scrolled)
    }

    // MARK: - Public Controls

    func setViewMode(_ mode: ViewMode) {
        guard viewMode != mode else { return }
        viewMode = mode
        layoutManager.viewMode = mode
        updateTextInsetsAndMeasure()
        applyStylingAndLayout()
        updatePlaceholderVisibility()
    }

    func applyTheme(_ newTheme: SiglaTheme) {
        theme = newTheme
        layoutManager.theme = newTheme
        scrollView.backgroundColor = newTheme.canvasBackground
        textView.backgroundColor = newTheme.canvasBackground
        textView.insertionPointColor = newTheme.accent
        textView.selectedTextAttributes = [
            .backgroundColor: newTheme.accent.withAlphaComponent(newTheme.isDark ? 0.34 : 0.22)
        ]
        placeholderTitle.textColor = newTheme.textSecondary.withAlphaComponent(0.62)
        placeholderHint.textColor = newTheme.textSecondary.withAlphaComponent(0.45)
        applyStylingAndLayout()
    }

    func adjustFontSize(delta: CGFloat) {
        fontSizeOffset = max(-3, min(10, fontSizeOffset + delta))
        updateTextInsetsAndMeasure()
        applyStylingAndLayout()
    }

    func resetFontSize() {
        fontSizeOffset = 0
        updateTextInsetsAndMeasure()
        applyStylingAndLayout()
    }

    func focus() {
        window?.makeFirstResponder(textView)
    }

    // MARK: - NSTextViewDelegate

    func textDidChange(_ notification: Notification) {
        guard !isStyling else { return }
        applyStylingAndLayout()
        updatePlaceholderVisibility()
        delegate?.editorDidChangeText(text)
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        guard !isStyling else { return }
        // Re-evaluate table editing state when caret enters/leaves a GFM table!
        if !tableDecorations.isEmpty && viewMode == .formatted {
            applyStylingAndLayout()
        }
        updateTypingAttributesForSelection()
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        let url: URL?
        if let u = link as? URL {
            url = u
        } else if let s = link as? String {
            url = URL(string: s)
        } else {
            url = nil
        }
        guard let target = url,
              let scheme = target.scheme?.lowercased(),
              scheme == "https" || scheme == "http" || scheme == "mailto" else {
            return false
        }
        NSWorkspace.shared.open(target)
        return true
    }

    private func updatePlaceholderVisibility() {
        placeholderView.isHidden = !textStorage.string.isEmpty
    }

    // MARK: - Styling Engine

    func applyStylingAndLayout() {
        guard !isStyling else { return }
        isStyling = true
        defer { isStyling = false }

        let fullRange = NSRange(location: 0, length: textStorage.length)
        let savedSelection = textView.selectedRange()

        let doc = parser.parse(textStorage.string)
        let ns = textStorage.string as NSString

        textStorage.beginEditing()

        if fullRange.length > 0 {
            textStorage.removeAttribute(.link, range: fullRange)
            textStorage.removeAttribute(.strikethroughStyle, range: fullRange)
            textStorage.removeAttribute(.underlineStyle, range: fullRange)
            textStorage.removeAttribute(.backgroundColor, range: fullRange)
            textStorage.removeAttribute(.toolTip, range: fullRange)
        }

        if viewMode == .textual {
            styleTextualMode(doc: doc, ns: ns, fullRange: fullRange)
        } else {
            styleFormattedMode(doc: doc, ns: ns, fullRange: fullRange, selection: savedSelection)
        }

        textStorage.endEditing()

        if fullRange.length > 0 {
            layoutManager.invalidateGlyphs(forCharacterRange: fullRange, changeInLength: 0, actualCharacterRange: nil)
            layoutManager.invalidateLayout(forCharacterRange: fullRange, actualCharacterRange: nil)
            layoutManager.invalidateDisplay(forCharacterRange: fullRange)
        }
        textView.needsDisplay = true
        updateTypingAttributesForSelection()
        rebuildTableOverlays(selection: savedSelection)
    }

    private func styleTextualMode(doc: ParsedMarkdownDocument, ns: NSString, fullRange: NSRange) {
        layoutManager.setHiddenRanges([])
        layoutManager.codeCards = []
        layoutManager.quotes = []
        layoutManager.rules = []
        layoutManager.listMarkers = []
        layoutManager.inlineCodes = []
        tableDecorations = []

        let bodyFont = SiglaTheme.monoFont(size: 13.5 + fontSizeOffset)
        let boldMono = SiglaTheme.monoFont(size: 13.5 + fontSizeOffset, bold: true)
        let para = NSMutableParagraphStyle()
        para.lineSpacing = 6.5
        para.paragraphSpacing = 3

        if fullRange.length > 0 {
            textStorage.setAttributes([
                .font: bodyFont,
                .foregroundColor: theme.textPrimary,
                .paragraphStyle: para
            ], range: fullRange)
        }

        for block in doc.blocks {
            // Subtle syntax coloring in raw Textual view so raw Markdown feels effortless to read!
            for marker in block.markerRanges {
                if marker.upperBound <= fullRange.length {
                    textStorage.addAttribute(.foregroundColor, value: theme.syntaxMarker, range: marker)
                }
            }
            switch block.kind {
            case .heading:
                let start = block.markerRanges.first?.upperBound ?? block.range.location
                let contentRange = NSRange(location: start, length: max(0, block.range.upperBound - start))
                if contentRange.length > 0 && contentRange.upperBound <= fullRange.length {
                    textStorage.addAttributes([
                        .font: boldMono,
                        .foregroundColor: theme.textPrimary
                    ], range: contentRange)
                }
            case .blockquote:
                let start = block.markerRanges.first?.upperBound ?? block.range.location
                let contentRange = NSRange(location: start, length: max(0, block.range.upperBound - start))
                if contentRange.length > 0 && contentRange.upperBound <= fullRange.length {
                    textStorage.addAttribute(.foregroundColor, value: theme.textSecondary, range: contentRange)
                }
            case .codeBlock(let language, _, _, let contentRange):
                if contentRange.length > 0 && contentRange.upperBound <= fullRange.length {
                    let snippet = ns.substring(with: contentRange)
                    for token in highlighter.tokenize(snippet, language: language) {
                        let absRange = NSRange(location: contentRange.location + token.range.location, length: token.range.length)
                        if absRange.upperBound <= fullRange.length {
                            textStorage.addAttribute(.foregroundColor, value: syntaxColor(for: token.kind), range: absRange)
                        }
                    }
                }
            case .table(let data):
                if data.separatorRange.upperBound <= fullRange.length {
                    textStorage.addAttribute(.foregroundColor, value: theme.syntaxMarker, range: data.separatorRange)
                }
            case .horizontalRule:
                if block.range.upperBound <= fullRange.length {
                    textStorage.addAttribute(.foregroundColor, value: theme.syntaxMarker, range: block.range)
                }
            default:
                break
            }

            for span in block.inlines {
                for m in span.markerRanges where m.upperBound <= fullRange.length {
                    textStorage.addAttribute(.foregroundColor, value: theme.syntaxMarker, range: m)
                }
                guard span.contentRange.upperBound <= fullRange.length else { continue }
                switch span.kind {
                case .bold, .boldItalic:
                    textStorage.addAttribute(.font, value: boldMono, range: span.contentRange)
                case .inlineCode:
                    textStorage.addAttribute(.foregroundColor, value: theme.accent, range: span.contentRange)
                case .link, .autolink:
                    textStorage.addAttribute(.foregroundColor, value: theme.link, range: span.contentRange)
                case .strikethrough:
                    textStorage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: span.contentRange)
                default:
                    break
                }
            }
        }
    }

    private func styleFormattedMode(doc: ParsedMarkdownDocument, ns: NSString, fullRange: NSRange, selection: NSRange) {
        var hidden: [NSRange] = []
        var codeCards: [CodeCardDecoration] = []
        var quotes: [QuoteDecoration] = []
        var rules: [HorizontalRuleDecoration] = []
        var listMarkers: [ListMarkerDecoration] = []
        var inlineCodes: [InlineCodeDecoration] = []
        var tables: [TableDecoration] = []

        let bodySize = 15.5 + fontSizeOffset
        let bodyFont = SiglaTheme.bodyFont(size: bodySize)
        let bodyPara = NSMutableParagraphStyle()
        bodyPara.lineSpacing = 6.0
        bodyPara.paragraphSpacing = 8.0

        if fullRange.length > 0 {
            textStorage.setAttributes([
                .font: bodyFont,
                .foregroundColor: theme.textPrimary,
                .paragraphStyle: bodyPara
            ], range: fullRange)
        }

        for block in doc.blocks {
            switch block.kind {
            case .blank:
                let p = NSMutableParagraphStyle()
                p.minimumLineHeight = 8
                p.maximumLineHeight = 14
                if block.range.upperBound <= fullRange.length {
                    textStorage.addAttribute(.paragraphStyle, value: p, range: block.range)
                }

            case .heading(let level):
                let baseFont = SiglaTheme.headingFont(level: level)
                let hFont = fontSizeOffset == 0
                    ? baseFont
                    : NSFont(descriptor: baseFont.fontDescriptor, size: max(12, baseFont.pointSize + fontSizeOffset)) ?? baseFont
                let p = NSMutableParagraphStyle()
                p.lineSpacing = level == 1 ? 3 : 4
                p.paragraphSpacingBefore = level == 1 ? 10 : (level == 2 ? 18 : 13)
                p.paragraphSpacing = level == 1 ? 8 : 5
                if block.range.upperBound <= fullRange.length {
                    textStorage.addAttributes([
                        .font: hFont,
                        .foregroundColor: theme.textPrimary,
                        .paragraphStyle: p
                    ], range: block.range)
                }
                hidden.append(contentsOf: block.markerRanges)
                applyInlines(block.inlines, baseFont: hFont, isQuote: false, fullLen: fullRange.length, hidden: &hidden, inlineCodes: &inlineCodes)

            case .paragraph:
                applyInlines(block.inlines, baseFont: bodyFont, isQuote: false, fullLen: fullRange.length, hidden: &hidden, inlineCodes: &inlineCodes)

            case .blockquote(let depth):
                let qFont = SiglaTheme.quoteFont(size: bodySize)
                let p = NSMutableParagraphStyle()
                let indent = CGFloat(14 + depth * 12)
                p.firstLineHeadIndent = indent
                p.headIndent = indent
                p.lineSpacing = 5.5
                p.paragraphSpacing = 5
                if block.range.upperBound <= fullRange.length {
                    textStorage.addAttributes([
                        .font: qFont,
                        .foregroundColor: theme.textPrimary.withAlphaComponent(0.92),
                        .paragraphStyle: p
                    ], range: block.range)
                }
                hidden.append(contentsOf: block.markerRanges)
                quotes.append(QuoteDecoration(blockRange: block.range, depth: depth))
                applyInlines(block.inlines, baseFont: qFont, isQuote: true, fullLen: fullRange.length, hidden: &hidden, inlineCodes: &inlineCodes)

            case .listItem(let kind, let indentLevel, let markerRange, let checkboxRange):
                let indent = CGFloat(24 + indentLevel * 22)
                let p = NSMutableParagraphStyle()
                p.firstLineHeadIndent = indent
                p.headIndent = indent
                p.lineSpacing = 5.0
                p.paragraphSpacing = 4.0
                if block.range.upperBound <= fullRange.length {
                    textStorage.addAttributes([
                        .font: bodyFont,
                        .foregroundColor: theme.textPrimary,
                        .paragraphStyle: p
                    ], range: block.range)
                }
                // Strike & dim completed task items
                if case .task(let checked) = kind, checked {
                    let contentStart = (checkboxRange ?? markerRange).upperBound
                    let contentRange = NSRange(location: contentStart, length: max(0, block.range.upperBound - contentStart))
                    if contentRange.length > 0 && contentRange.upperBound <= fullRange.length {
                        textStorage.addAttributes([
                            .foregroundColor: theme.textSecondary,
                            .strikethroughStyle: NSUnderlineStyle.single.rawValue
                        ], range: contentRange)
                    }
                }
                hidden.append(contentsOf: block.markerRanges)
                listMarkers.append(ListMarkerDecoration(
                    kind: kind,
                    indentLevel: indentLevel,
                    lineRange: block.range,
                    markerRange: markerRange,
                    checkboxRange: checkboxRange,
                    gutterX: indent - 14
                ))
                applyInlines(block.inlines, baseFont: bodyFont, isQuote: false, fullLen: fullRange.length, hidden: &hidden, inlineCodes: &inlineCodes)

            case .codeBlock(let language, let openFence, let closeFence, let contentRange):
                let codeFont = SiglaTheme.monoFont(size: 13.0 + fontSizeOffset)
                let codePara = NSMutableParagraphStyle()
                codePara.firstLineHeadIndent = 18
                codePara.headIndent = 18
                codePara.lineSpacing = 4.5
                codePara.paragraphSpacing = 0

                let fencePara = NSMutableParagraphStyle()
                fencePara.minimumLineHeight = 16
                fencePara.maximumLineHeight = 16
                fencePara.paragraphSpacing = 0

                if block.range.upperBound <= fullRange.length {
                    textStorage.addAttributes([
                        .font: codeFont,
                        .foregroundColor: theme.textPrimary,
                        .paragraphStyle: codePara
                    ], range: block.range)
                }
                if openFence.upperBound <= fullRange.length {
                    textStorage.addAttributes([
                        .font: NSFont.systemFont(ofSize: 9),
                        .foregroundColor: NSColor.clear,
                        .paragraphStyle: fencePara
                    ], range: openFence)
                }
                if let cf = closeFence, cf.upperBound <= fullRange.length {
                    textStorage.addAttributes([
                        .font: NSFont.systemFont(ofSize: 9),
                        .foregroundColor: NSColor.clear,
                        .paragraphStyle: fencePara
                    ], range: cf)
                }
                hidden.append(contentsOf: block.markerRanges)
                if contentRange.length > 0 && contentRange.upperBound <= fullRange.length {
                    let snippet = ns.substring(with: contentRange)
                    for token in highlighter.tokenize(snippet, language: language) {
                        let absRange = NSRange(location: contentRange.location + token.range.location, length: token.range.length)
                        if absRange.upperBound <= fullRange.length {
                            textStorage.addAttribute(.foregroundColor, value: syntaxColor(for: token.kind), range: absRange)
                        }
                    }
                }
                codeCards.append(CodeCardDecoration(blockRange: block.range, language: language, isUnclosed: closeFence == nil))

            case .horizontalRule:
                let p = NSMutableParagraphStyle()
                p.minimumLineHeight = 26
                p.maximumLineHeight = 26
                p.paragraphSpacingBefore = 6
                p.paragraphSpacing = 6
                if block.range.upperBound <= fullRange.length {
                    textStorage.addAttribute(.paragraphStyle, value: p, range: block.range)
                }
                hidden.append(contentsOf: block.markerRanges)
                rules.append(HorizontalRuleDecoration(blockRange: block.range))

            case .table(let data):
                let caretInside = (selection.location >= block.range.location && selection.location <= block.range.upperBound)
                    || (selection.upperBound > block.range.location && selection.location < block.range.upperBound && selection.length > 0)
                if caretInside {
                    // Show clean editable raw monospace table while caret is inside!
                    let tFont = SiglaTheme.monoFont(size: 13.0 + fontSizeOffset)
                    let tp = NSMutableParagraphStyle()
                    tp.lineSpacing = 4.0
                    tp.paragraphSpacing = 2.0
                    if block.range.upperBound <= fullRange.length {
                        textStorage.addAttributes([
                            .font: tFont,
                            .foregroundColor: theme.textPrimary,
                            .paragraphStyle: tp
                        ], range: block.range)
                    }
                    if data.separatorRange.upperBound <= fullRange.length {
                        textStorage.addAttribute(.foregroundColor, value: theme.syntaxMarker, range: data.separatorRange)
                    }
                } else {
                    // Reserve exact vertical height for rendered table overlay card!
                    let cardWidth = max(240, layoutManager.columnWidth - 12)
                    let tempOverlay = MarkdownTableOverlayView(tableData: data, theme: theme, width: cardWidth, onClickToEdit: {})
                    let tableHeight = tempOverlay.frame.height + 16
                    let collapsed = NSMutableParagraphStyle()
                    collapsed.minimumLineHeight = 0.5
                    collapsed.maximumLineHeight = 0.5
                    collapsed.lineSpacing = 0
                    collapsed.paragraphSpacing = 0
                    if block.range.upperBound <= fullRange.length {
                        textStorage.addAttributes([
                            .font: NSFont.systemFont(ofSize: 0.5),
                            .foregroundColor: NSColor.clear,
                            .paragraphStyle: collapsed
                        ], range: block.range)
                        hidden.append(block.range)
                        // Reserve total height cleanly on the final line fragment of the table block
                        let spacerPara = NSMutableParagraphStyle()
                        spacerPara.minimumLineHeight = tableHeight
                        spacerPara.maximumLineHeight = tableHeight
                        spacerPara.lineSpacing = 0
                        spacerPara.paragraphSpacing = 8
                        let lastLineStart = ns.lineRange(for: NSRange(location: max(block.range.location, block.range.upperBound - 1), length: 0)).location
                        let lastLineRange = NSRange(location: lastLineStart, length: block.range.upperBound - lastLineStart)
                        if lastLineRange.length > 0 && lastLineRange.upperBound <= fullRange.length {
                            textStorage.addAttribute(.paragraphStyle, value: spacerPara, range: lastLineRange)
                        }
                    }
                    tables.append(TableDecoration(blockRange: block.range, data: data))
                }
            }
        }

        layoutManager.setHiddenRanges(hidden)
        layoutManager.codeCards = codeCards
        layoutManager.quotes = quotes
        layoutManager.rules = rules
        layoutManager.listMarkers = listMarkers
        layoutManager.inlineCodes = inlineCodes
        tableDecorations = tables
    }

    private func applyInlines(
        _ spans: [InlineSpan],
        baseFont: NSFont,
        isQuote: Bool,
        fullLen: Int,
        hidden: inout [NSRange],
        inlineCodes: inout [InlineCodeDecoration]
    ) {
        let sz = baseFont.pointSize
        for span in spans {
            hidden.append(contentsOf: span.markerRanges)
            guard span.contentRange.length > 0, span.contentRange.upperBound <= fullLen else { continue }
            switch span.kind {
            case .bold:
                let f = isQuote ? SiglaTheme.quoteFont(size: sz, bold: true) : SiglaTheme.bodyFont(size: sz, bold: true)
                textStorage.addAttribute(.font, value: f, range: span.contentRange)
            case .italic:
                let f = isQuote ? SiglaTheme.quoteFont(size: sz) : SiglaTheme.bodyFont(size: sz, italic: true)
                textStorage.addAttribute(.font, value: f, range: span.contentRange)
            case .boldItalic:
                let f = isQuote ? SiglaTheme.quoteFont(size: sz, bold: true) : SiglaTheme.bodyFont(size: sz, bold: true, italic: true)
                textStorage.addAttribute(.font, value: f, range: span.contentRange)
            case .strikethrough:
                textStorage.addAttributes([
                    .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                    .foregroundColor: theme.textSecondary
                ], range: span.contentRange)
            case .inlineCode:
                textStorage.addAttributes([
                    .font: SiglaTheme.monoFont(size: max(11.5, sz - 2.0)),
                    .foregroundColor: theme.isDark ? NSColor(hex: 0xE8C297) : NSColor(hex: 0x7A421D)
                ], range: span.contentRange)
                inlineCodes.append(InlineCodeDecoration(range: span.contentRange))
            case .link(let url):
                textStorage.addAttributes([
                    .foregroundColor: theme.link,
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                    .underlineColor: theme.link.withAlphaComponent(0.35),
                    .link: url,
                    .toolTip: url
                ], range: span.contentRange)
            case .autolink(let url):
                textStorage.addAttributes([
                    .foregroundColor: theme.link,
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                    .underlineColor: theme.link.withAlphaComponent(0.35),
                    .link: url
                ], range: span.contentRange)
            case .image(_, let url):
                textStorage.addAttributes([
                    .foregroundColor: theme.link,
                    .font: SiglaTheme.bodyFont(size: sz - 1, italic: true),
                    .link: url
                ], range: span.contentRange)
            }
        }
    }

    private func syntaxColor(for kind: SyntaxTokenKind) -> NSColor {
        switch kind {
        case .keyword: return theme.codeKeyword
        case .string: return theme.codeString
        case .comment: return theme.codeComment
        case .number: return theme.codeNumber
        case .typeName: return theme.codeType
        case .property: return theme.codeProperty
        }
    }

    private func updateTypingAttributesForSelection() {
        let baseFont = viewMode == .formatted
            ? SiglaTheme.bodyFont(size: 15.5 + fontSizeOffset)
            : SiglaTheme.monoFont(size: 13.5 + fontSizeOffset)
        let para = NSMutableParagraphStyle()
        para.lineSpacing = viewMode == .formatted ? 6.0 : 6.5
        para.paragraphSpacing = viewMode == .formatted ? 8.0 : 3.0
        textView.typingAttributes = [
            .font: baseFont,
            .foregroundColor: theme.textPrimary,
            .paragraphStyle: para
        ]
    }

    // MARK: - Table Overlays

    private func rebuildTableOverlays(selection: NSRange) {
        for v in tableOverlays {
            v.removeFromSuperview()
        }
        tableOverlays.removeAll()

        guard viewMode == .formatted else { return }
        let width = max(240, layoutManager.columnWidth - 12)
        for dec in tableDecorations {
            let blockRange = dec.blockRange
            let overlay = MarkdownTableOverlayView(tableData: dec.data, theme: theme, width: width) { [weak self] in
                guard let self else { return }
                let safeLoc = min(blockRange.location, self.textStorage.length)
                self.textView.setSelectedRange(NSRange(location: safeLoc, length: 0))
                self.window?.makeFirstResponder(self.textView)
                self.applyStylingAndLayout()
            }
            textView.addSubview(overlay)
            tableOverlays.append(overlay)
        }
        layoutTableOverlays()
    }

    private func layoutTableOverlays() {
        guard viewMode == .formatted, !tableOverlays.isEmpty else { return }
        layoutManager.ensureLayout(for: textView.textContainer!)
        let origin = textView.textContainerOrigin
        let pad = textView.textContainer?.lineFragmentPadding ?? 6
        let width = max(240, layoutManager.columnWidth - 12)

        for (idx, overlay) in tableOverlays.enumerated() where idx < tableDecorations.count {
            let dec = tableDecorations[idx]
            guard dec.blockRange.upperBound <= textStorage.length else { continue }
            let gRange = layoutManager.glyphRange(forCharacterRange: dec.blockRange, actualCharacterRange: nil)
            guard gRange.length > 0 else { continue }
            overlay.recomputeLayout(forWidth: width)
            var minY = CGFloat.greatestFiniteMagnitude
            layoutManager.enumerateLineFragments(forGlyphRange: gRange) { lfRect, _, _, _, _ in
                minY = min(minY, lfRect.minY)
            }
            guard minY < CGFloat.greatestFiniteMagnitude else { continue }
            overlay.frame.origin = NSPoint(x: origin.x + pad, y: origin.y + minY + 4)
        }
    }
}
