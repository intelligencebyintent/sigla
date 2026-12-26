import AppKit
import SiglaCore
import UniformTypeIdentifiers
import WebKit

/// Sleek warm-paper segmented pill toggle for Textual | Formatted mode in the unified titlebar.
@MainActor
final class ModeToggleControl: NSView {
    var mode: ViewMode = .formatted {
        didSet { needsDisplay = true }
    }
    var theme: SiglaTheme = .light {
        didSet { needsDisplay = true }
    }
    var onSelect: ((ViewMode) -> Void)?

    private var hoveredSegment: ViewMode?
    private var trackingRef: NSTrackingArea?

    override var intrinsicContentSize: NSSize {
        NSSize(width: 158, height: 26)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        toolTip = "Toggle between raw Markdown and formatted output (⌘E)"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingRef { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingRef = area
    }

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let target: ViewMode = pt.x < bounds.midX ? .textual : .formatted
        if hoveredSegment != target {
            hoveredSegment = target
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        hoveredSegment = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let target: ViewMode = pt.x < bounds.midX ? .textual : .formatted
        if mode != target {
            mode = target
            onSelect?(target)
        } else {
            // Clicking active side stays cleanly selected
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let trackRect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let track = NSBezierPath(roundedRect: trackRect, xRadius: 7, yRadius: 7)
        theme.surfaceBackground.setFill()
        track.fill()
        theme.hairline.setStroke()
        track.lineWidth = 0.85
        track.stroke()

        let pad: CGFloat = 2.5
        let halfW = (bounds.width - pad * 2) / 2
        let pillRect: NSRect
        if mode == .textual {
            pillRect = NSRect(x: pad, y: pad, width: halfW, height: bounds.height - pad * 2)
        } else {
            pillRect = NSRect(x: pad + halfW, y: pad, width: halfW, height: bounds.height - pad * 2)
        }
        let pill = NSBezierPath(roundedRect: pillRect, xRadius: 5, yRadius: 5)
        (theme.isDark ? NSColor(hex: 0x2D2C32) : NSColor.white).setFill()
        pill.fill()
        theme.hairline.withAlphaComponent(theme.isDark ? 0.9 : 0.75).setStroke()
        pill.lineWidth = 0.65
        pill.stroke()

        drawLabel("Textual", in: NSRect(x: pad, y: 0, width: halfW, height: bounds.height), active: mode == .textual, hovered: hoveredSegment == .textual)
        drawLabel("Formatted", in: NSRect(x: pad + halfW, y: 0, width: halfW, height: bounds.height), active: mode == .formatted, hovered: hoveredSegment == .formatted)
    }

    private func drawLabel(_ text: String, in rect: NSRect, active: Bool, hovered: Bool) {
        let color: NSColor
        if active {
            color = theme.textPrimary
        } else if hovered {
            color = theme.textPrimary.withAlphaComponent(0.78)
        } else {
            color = theme.textSecondary
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11.5, weight: active ? .semibold : .medium),
            .foregroundColor: color
        ]
        let str = text as NSString
        let size = str.size(withAttributes: attrs)
        str.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2 + 0.5), withAttributes: attrs)
    }
}

/// Minimal header bar that lets users drag the window anywhere empty while keeping chrome whisper-quiet.
@MainActor
final class TitlebarChromeView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
}

@MainActor
final class DocumentWindowController: NSWindowController, NSWindowDelegate, MarkdownEditorDelegate {
    let editorView: MarkdownEditorView
    private let rootView: NSView
    private let headerView: TitlebarChromeView
    private let headerHairline: NSView
    private let titleLabel: NSTextField
    private let dirtyDot: NSView
    private let modeToggle: ModeToggleControl
    private let copyButton: NSButton
    private let newButton: NSButton
    private let moreButton: NSButton
    private var copyFeedbackWorkItem: DispatchWorkItem?
    private var temporaryStatusMessage: String?

    private let footerView: NSView
    private let footerHairline: NSView
    private let statsLabel: NSTextField
    private let statusRightLabel: NSTextField

    private weak var appDelegate: AppDelegate?
    private let htmlRenderer = MarkdownHTMLRenderer()
    private var appearanceObservation: NSKeyValueObservation?
    private var pdfWebView: WKWebView?

    private(set) var fileURL: URL?
    private(set) var isDirty: Bool = false
    private(set) var currentViewMode: ViewMode
    private var isClosingConfirmed = false
    private var appearanceMode: AppearanceMode

    var isBlankUntouched: Bool {
        editorView.text.isEmpty && fileURL == nil && !isDirty
    }

    init(
        appDelegate: AppDelegate,
        initialMode: ViewMode,
        appearanceMode: AppearanceMode,
        fileURL: URL? = nil,
        initialText: String = "",
        cascadeFrom originPoint: NSPoint? = nil
    ) {
        self.appDelegate = appDelegate
        self.currentViewMode = initialMode
        self.appearanceMode = appearanceMode
        self.fileURL = fileURL

        let frame = NSRect(x: 0, y: 0, width: 920, height: 680)
        let window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = false
        window.minSize = NSSize(width: 520, height: 380)
        window.collectionBehavior = [.fullScreenPrimary]
        window.tabbingMode = .disallowed

        rootView = NSView(frame: frame)
        rootView.wantsLayer = true

        headerView = TitlebarChromeView()
        headerView.translatesAutoresizingMaskIntoConstraints = false
        headerView.wantsLayer = true

        headerHairline = NSView()
        headerHairline.translatesAutoresizingMaskIntoConstraints = false
        headerHairline.wantsLayer = true
        headerHairline.alphaValue = 0

        titleLabel = NSTextField(labelWithString: "Untitled")
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.alignment = .center

        dirtyDot = NSView()
        dirtyDot.translatesAutoresizingMaskIntoConstraints = false
        dirtyDot.wantsLayer = true
        dirtyDot.layer?.cornerRadius = 3
        dirtyDot.isHidden = true

        modeToggle = ModeToggleControl(frame: NSRect(x: 0, y: 0, width: 158, height: 26))
        modeToggle.translatesAutoresizingMaskIntoConstraints = false
        modeToggle.mode = initialMode

        copyButton = NSButton()
        copyButton.translatesAutoresizingMaskIntoConstraints = false
        copyButton.isBordered = false
        copyButton.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: "Copy Document")
        copyButton.symbolConfiguration = .init(pointSize: 13.0, weight: .regular)
        copyButton.toolTip = "Copy formatted text (for Substack, Google Docs, Mail)"

        newButton = NSButton()
        newButton.translatesAutoresizingMaskIntoConstraints = false
        newButton.isBordered = false
        newButton.image = NSImage(systemSymbolName: "square.and.pencil", accessibilityDescription: "New Window")
        newButton.symbolConfiguration = .init(pointSize: 13.5, weight: .regular)
        newButton.toolTip = "New Blank Window (⌘N)"

        moreButton = NSButton()
        moreButton.translatesAutoresizingMaskIntoConstraints = false
        moreButton.isBordered = false
        moreButton.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: "Document Actions")
        moreButton.symbolConfiguration = .init(pointSize: 14, weight: .regular)
        moreButton.toolTip = "Save, Export, and Options"

        editorView = MarkdownEditorView(frame: frame)
        editorView.translatesAutoresizingMaskIntoConstraints = false

        footerView = NSView()
        footerView.translatesAutoresizingMaskIntoConstraints = false
        footerView.wantsLayer = true

        footerHairline = NSView()
        footerHairline.translatesAutoresizingMaskIntoConstraints = false
        footerHairline.wantsLayer = true

        statsLabel = NSTextField(labelWithString: "")
        statsLabel.translatesAutoresizingMaskIntoConstraints = false
        statsLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)

        statusRightLabel = NSTextField(labelWithString: "")
        statusRightLabel.translatesAutoresizingMaskIntoConstraints = false
        statusRightLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        statusRightLabel.alignment = .right

        super.init(window: window)

        window.delegate = self
        window.contentView = rootView

        buildLayout()
        wireActions()

        editorView.delegate = self
        editorView.setViewMode(initialMode)
        editorView.activeHotKeyHint = appDelegate.hotKeyDescriptor.displayString
        if !initialText.isEmpty {
            editorView.text = initialText
        }

        applyAppearanceMode(appearanceMode)
        updateHeaderTitle()
        updateFooter()

        appearanceObservation = window.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in
                self?.refreshThemeFromAppearance()
            }
        }

        if let originPoint {
            let nextOrigin = NSPoint(x: originPoint.x + 28, y: originPoint.y - 28)
            window.setFrameTopLeftPoint(nextOrigin)
            if let screen = window.screen ?? NSScreen.main {
                let vf = screen.visibleFrame
                if window.frame.minY < vf.minY + 40 || window.frame.maxX > vf.maxX - 20 {
                    window.center()
                }
            }
        } else {
            window.center()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    private func buildLayout() {
        rootView.addSubview(editorView)
        rootView.addSubview(headerView)
        rootView.addSubview(footerView)

        headerView.addSubview(titleLabel)
        headerView.addSubview(dirtyDot)
        headerView.addSubview(modeToggle)
        headerView.addSubview(copyButton)
        headerView.addSubview(newButton)
        headerView.addSubview(moreButton)
        headerView.addSubview(headerHairline)

        footerView.addSubview(footerHairline)
        footerView.addSubview(statsLabel)
        footerView.addSubview(statusRightLabel)

        NSLayoutConstraint.activate([
            headerView.topAnchor.constraint(equalTo: rootView.topAnchor),
            headerView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            headerView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            headerView.heightAnchor.constraint(equalToConstant: 44),

            headerHairline.leadingAnchor.constraint(equalTo: headerView.leadingAnchor),
            headerHairline.trailingAnchor.constraint(equalTo: headerView.trailingAnchor),
            headerHairline.bottomAnchor.constraint(equalTo: headerView.bottomAnchor),
            headerHairline.heightAnchor.constraint(equalToConstant: 1),

            titleLabel.centerXAnchor.constraint(equalTo: headerView.centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: headerView.leadingAnchor, constant: 88),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: modeToggle.leadingAnchor, constant: -12),

            dirtyDot.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
            dirtyDot.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            dirtyDot.widthAnchor.constraint(equalToConstant: 6),
            dirtyDot.heightAnchor.constraint(equalToConstant: 6),

            moreButton.trailingAnchor.constraint(equalTo: headerView.trailingAnchor, constant: -14),
            moreButton.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            moreButton.widthAnchor.constraint(equalToConstant: 26),
            moreButton.heightAnchor.constraint(equalToConstant: 26),

            newButton.trailingAnchor.constraint(equalTo: moreButton.leadingAnchor, constant: -6),
            newButton.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            newButton.widthAnchor.constraint(equalToConstant: 26),
            newButton.heightAnchor.constraint(equalToConstant: 26),

            copyButton.trailingAnchor.constraint(equalTo: newButton.leadingAnchor, constant: -6),
            copyButton.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            copyButton.widthAnchor.constraint(equalToConstant: 26),
            copyButton.heightAnchor.constraint(equalToConstant: 26),

            modeToggle.trailingAnchor.constraint(equalTo: copyButton.leadingAnchor, constant: -12),
            modeToggle.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            modeToggle.widthAnchor.constraint(equalToConstant: 158),
            modeToggle.heightAnchor.constraint(equalToConstant: 26),

            editorView.topAnchor.constraint(equalTo: headerView.bottomAnchor),
            editorView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            editorView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            editorView.bottomAnchor.constraint(equalTo: footerView.topAnchor),

            footerView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            footerView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            footerView.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),
            footerView.heightAnchor.constraint(equalToConstant: 26),

            footerHairline.topAnchor.constraint(equalTo: footerView.topAnchor),
            footerHairline.leadingAnchor.constraint(equalTo: footerView.leadingAnchor),
            footerHairline.trailingAnchor.constraint(equalTo: footerView.trailingAnchor),
            footerHairline.heightAnchor.constraint(equalToConstant: 1),

            statsLabel.leadingAnchor.constraint(equalTo: footerView.leadingAnchor, constant: 16),
            statsLabel.centerYAnchor.constraint(equalTo: footerView.centerYAnchor),

            statusRightLabel.trailingAnchor.constraint(equalTo: footerView.trailingAnchor, constant: -16),
            statusRightLabel.centerYAnchor.constraint(equalTo: footerView.centerYAnchor)
        ])
    }

    private func wireActions() {
        modeToggle.onSelect = { [weak self] mode in
            self?.setViewMode(mode)
        }
        copyButton.target = self
        copyButton.action = #selector(handleCopyButton)
        newButton.target = self
        newButton.action = #selector(handleNewWindow)
        moreButton.target = self
        moreButton.action = #selector(handleMoreMenu(_:))
    }

    func focusEditor() {
        window?.makeKeyAndOrderFront(nil)
        editorView.focus()
    }

    func setViewMode(_ mode: ViewMode) {
        currentViewMode = mode
        modeToggle.mode = mode
        editorView.setViewMode(mode)
        appDelegate?.defaultViewMode = mode
        updateCopyButtonTooltip()
        updateFooter()
    }

    func toggleViewMode() {
        setViewMode(currentViewMode == .formatted ? .textual : .formatted)
    }

    func applyAppearanceMode(_ mode: AppearanceMode) {
        appearanceMode = mode
        switch mode {
        case .system:
            window?.appearance = nil
        case .light:
            window?.appearance = NSAppearance(named: .aqua)
        case .dark:
            window?.appearance = NSAppearance(named: .darkAqua)
        }
        refreshThemeFromAppearance()
    }

    func updateHotKeyHint(_ hint: String) {
        editorView.activeHotKeyHint = hint
        updateFooter()
    }

    private func refreshThemeFromAppearance() {
        let theme = SiglaTheme.current(for: window?.effectiveAppearance)
        window?.backgroundColor = theme.canvasBackground
        rootView.layer?.backgroundColor = theme.canvasBackground.cgColor
        headerView.layer?.backgroundColor = theme.chromeBackground.cgColor
        headerHairline.layer?.backgroundColor = theme.hairline.cgColor
        footerView.layer?.backgroundColor = theme.chromeBackground.cgColor
        footerHairline.layer?.backgroundColor = theme.hairline.withAlphaComponent(0.7).cgColor
        titleLabel.textColor = theme.textSecondary
        dirtyDot.layer?.backgroundColor = theme.accent.cgColor
        copyButton.contentTintColor = (copyFeedbackWorkItem != nil) ? theme.accent : theme.textSecondary
        newButton.contentTintColor = theme.textSecondary
        moreButton.contentTintColor = theme.textSecondary
        statsLabel.textColor = theme.textSecondary.withAlphaComponent(0.85)
        statusRightLabel.textColor = theme.textSecondary.withAlphaComponent(0.85)
        modeToggle.theme = theme
        editorView.applyTheme(theme)
    }

    private func updateHeaderTitle() {
        let title: String
        if let fileURL {
            title = fileURL.lastPathComponent
        } else {
            let trimmed = editorView.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                title = "Untitled"
            } else {
                title = FilenameSuggester.suggestedFilename(for: editorView.text, fallback: "Untitled")
            }
        }
        titleLabel.stringValue = title
        window?.title = title
        window?.representedURL = fileURL
        window?.isDocumentEdited = isDirty
        dirtyDot.isHidden = !isDirty
    }

    private func updateFooter() {
        let stats = DocumentStats.compute(for: editorView.text)
        if stats.words == 0 {
            statsLabel.stringValue = "Blank sheet"
        } else {
            let wLabel = stats.words == 1 ? "word" : "words"
            let cLabel = stats.characters == 1 ? "char" : "chars"
            statsLabel.stringValue = "\(stats.words) \(wLabel)  ·  \(stats.characters) \(cLabel)  ·  \(stats.readingMinutes) min read"
        }

        let saveState: String
        if fileURL != nil && !isDirty {
            saveState = "Saved"
        } else if isDirty {
            saveState = "Unsaved"
        } else {
            saveState = "Draft"
        }
        if let temporaryStatusMessage {
            statusRightLabel.stringValue = temporaryStatusMessage
        } else {
            statusRightLabel.stringValue = "\(currentViewMode.displayName)  ·  \(saveState)"
        }
    }

    private func updateCopyButtonTooltip() {
        if currentViewMode == .formatted {
            copyButton.toolTip = "Copy formatted text (pastes cleanly into Substack, Google Docs, Mail)"
        } else {
            copyButton.toolTip = "Copy raw Markdown"
        }
    }

    private func flashCopyFeedback(_ message: String) {
        copyFeedbackWorkItem?.cancel()
        let theme = SiglaTheme.current(for: window?.effectiveAppearance)
        copyButton.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: "Copied")
        copyButton.contentTintColor = theme.accent
        temporaryStatusMessage = message
        updateFooter()

        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let currentTheme = SiglaTheme.current(for: self.window?.effectiveAppearance)
            self.copyButton.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: "Copy Document")
            self.copyButton.contentTintColor = currentTheme.textSecondary
            self.temporaryStatusMessage = nil
            self.copyFeedbackWorkItem = nil
            self.updateFooter()
        }
        copyFeedbackWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    // MARK: - MarkdownEditorDelegate

    func editorDidChangeText(_ text: String) {
        if !text.isEmpty || fileURL != nil {
            isDirty = true
        } else {
            isDirty = false
        }
        updateHeaderTitle()
        updateFooter()
    }

    func editorDidReceiveDroppedFile(_ url: URL) {
        if isBlankUntouched {
            loadFile(from: url)
        } else {
            appDelegate?.openFile(at: url)
        }
    }

    func editorDidToggleScrollPosition(isScrolled: Bool) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            headerHairline.animator().alphaValue = isScrolled ? 0.9 : 0
        }
    }

    // MARK: - File Operations

    func loadFile(from url: URL) {
        do {
            let content = try String(contentsOf: url, encoding: .utf8)
            fileURL = url
            isDirty = false
            editorView.text = content
            updateHeaderTitle()
            updateFooter()
            appDelegate?.noteRecentFile(url)
        } catch {
            showError(title: "Couldn't Open File", message: error.localizedDescription)
        }
    }

    @discardableResult
    func saveDocument(forceSaveAs: Bool = false) -> Bool {
        if !forceSaveAs, let url = fileURL {
            return writeText(to: url)
        }
        guard let window else { return false }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [
            UTType(filenameExtension: "md") ?? .plainText,
            .plainText
        ]
        panel.allowsOtherFileTypes = true
        panel.canCreateDirectories = true
        let suggested = fileURL?.deletingPathExtension().lastPathComponent
            ?? FilenameSuggester.suggestedFilename(for: editorView.text, fallback: "Untitled")
        panel.nameFieldStringValue = "\(suggested).md"
        panel.title = "Save Markdown File"
        panel.prompt = "Save"

        if let existingDir = fileURL?.deletingLastPathComponent() {
            panel.directoryURL = existingDir
        }

        let response = panel.runModal()
        guard response == .OK, let targetURL = panel.url else {
            window.makeKeyAndOrderFront(nil)
            return false
        }
        var finalURL = targetURL
        if finalURL.pathExtension.isEmpty {
            finalURL = finalURL.appendingPathExtension("md")
        }
        return writeText(to: finalURL)
    }

    private func writeText(to url: URL) -> Bool {
        do {
            try editorView.text.write(to: url, atomically: true, encoding: .utf8)
            fileURL = url
            isDirty = false
            updateHeaderTitle()
            updateFooter()
            appDelegate?.noteRecentFile(url)
            return true
        } catch {
            showError(title: "Couldn't Save File", message: error.localizedDescription)
            return false
        }
    }

    func exportHTML() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.canCreateDirectories = true
        let suggested = fileURL?.deletingPathExtension().lastPathComponent
            ?? FilenameSuggester.suggestedFilename(for: editorView.text, fallback: "Untitled")
        panel.nameFieldStringValue = "\(suggested).html"
        panel.title = "Export as HTML"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let html = htmlRenderer.renderFullDocumentHTML(editorView.text, title: suggested, dark: false)
        do {
            try html.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            showError(title: "Couldn't Export HTML", message: error.localizedDescription)
        }
    }

    func exportPDF() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        let suggested = fileURL?.deletingPathExtension().lastPathComponent
            ?? FilenameSuggester.suggestedFilename(for: editorView.text, fallback: "Untitled")
        panel.nameFieldStringValue = "\(suggested).pdf"
        panel.title = "Export as PDF"
        guard panel.runModal() == .OK, let targetURL = panel.url else { return }

        let html = htmlRenderer.renderFullDocumentHTML(editorView.text, title: suggested, dark: false)
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 612, height: 792))
        self.pdfWebView = web
        web.loadHTMLString(html, baseURL: nil)

        // Wait briefly for HTML render then create paginated PDF
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            let config = WKPDFConfiguration()
            web.createPDF(configuration: config) { result in
                Task { @MainActor in
                    self?.pdfWebView = nil
                    switch result {
                    case .success(let data):
                        do {
                            try data.write(to: targetURL, options: .atomic)
                        } catch {
                            self?.showError(title: "Couldn't Write PDF", message: error.localizedDescription)
                        }
                    case .failure(let error):
                        self?.showError(title: "Couldn't Export PDF", message: error.localizedDescription)
                    }
                }
            }
        }
    }

    func copyAsHTML() {
        let html = htmlRenderer.renderBodyHTML(editorView.text, forClipboard: true)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(html, forType: .string)
        flashCopyFeedback("Copied HTML")
    }

    func copyAsRichText() {
        SiglaTextView.writeFormattedToPasteboard(editorView.text)
        flashCopyFeedback("Copied formatted")
    }

    @objc private func handleCopyButton() {
        let text = editorView.text
        guard !text.isEmpty else { return }
        let sel = editorView.textView.selectedRange()
        let targetMarkdown: String
        if sel.length > 0 {
            let expanded = currentViewMode == .formatted
                ? MarkdownHTMLRenderer.expandSelectionToMarkers(
                    selectedRange: sel,
                    hiddenRanges: editorView.layoutManager.hiddenRanges,
                    source: text
                )
                : sel
            targetMarkdown = (text as NSString).substring(with: expanded)
        } else {
            targetMarkdown = text
        }

        if currentViewMode == .formatted {
            SiglaTextView.writeFormattedToPasteboard(targetMarkdown)
            flashCopyFeedback(sel.length > 0 ? "Copied selection formatted" : "Copied formatted")
        } else {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(targetMarkdown, forType: .string)
            flashCopyFeedback(sel.length > 0 ? "Copied selection" : "Copied Markdown")
        }
    }

    // MARK: - Actions

    @objc private func handleNewWindow() {
        appDelegate?.openNewBlankWindow(forceNew: true)
    }

    @objc private func handleMoreMenu(_ sender: NSButton) {
        let menu = NSMenu()
        let saveItem = NSMenuItem(title: "Save", action: #selector(menuSave), keyEquivalent: "s")
        saveItem.target = self
        menu.addItem(saveItem)

        let saveAsItem = NSMenuItem(title: "Save As…", action: #selector(menuSaveAs), keyEquivalent: "S")
        saveAsItem.keyEquivalentModifierMask = [.command, .shift]
        saveAsItem.target = self
        menu.addItem(saveAsItem)

        let openItem = NSMenuItem(title: "Open…", action: #selector(AppDelegate.openDocument(_:)), keyEquivalent: "o")
        openItem.target = appDelegate
        menu.addItem(openItem)

        if let app = appDelegate {
            let recentItem = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
            let recentSub = NSMenu(title: "Open Recent")
            app.populateRecentFilesMenu(recentSub)
            recentItem.submenu = recentSub
            menu.addItem(recentItem)
        }

        menu.addItem(.separator())

        let copyRTF = NSMenuItem(title: "Copy as Rich Text", action: #selector(menuCopyRichText), keyEquivalent: "")
        copyRTF.target = self
        menu.addItem(copyRTF)

        let copyHTML = NSMenuItem(title: "Copy as HTML", action: #selector(menuCopyHTML), keyEquivalent: "")
        copyHTML.target = self
        menu.addItem(copyHTML)

        let expHTML = NSMenuItem(title: "Export as HTML…", action: #selector(menuExportHTML), keyEquivalent: "")
        expHTML.target = self
        menu.addItem(expHTML)

        let expPDF = NSMenuItem(title: "Export as PDF…", action: #selector(menuExportPDF), keyEquivalent: "")
        expPDF.target = self
        menu.addItem(expPDF)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "Settings & Hotkey…", action: #selector(AppDelegate.showSettings(_:)), keyEquivalent: ",")
        settingsItem.target = appDelegate
        menu.addItem(settingsItem)

        let pt = NSPoint(x: 0, y: sender.bounds.height + 4)
        menu.popUp(positioning: nil, at: pt, in: sender)
    }

    @objc private func menuSave() { saveDocument(forceSaveAs: false) }
    @objc private func menuSaveAs() { saveDocument(forceSaveAs: true) }
    @objc private func menuCopyRichText() { copyAsRichText() }
    @objc private func menuCopyHTML() { copyAsHTML() }
    @objc private func menuExportHTML() { exportHTML() }
    @objc private func menuExportPDF() { exportPDF() }

    // MARK: - NSWindowDelegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if isClosingConfirmed || !isDirty || editorView.text.isEmpty && fileURL == nil {
            return true
        }
        let alert = NSAlert()
        alert.messageText = "Save changes to \"\(titleLabel.stringValue)\"?"
        alert.informativeText = "Your Markdown changes will be lost if you close this window without saving."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")

        let resp = alert.runModal()
        switch resp {
        case .alertFirstButtonReturn:
            return saveDocument(forceSaveAs: false)
        case .alertSecondButtonReturn:
            isClosingConfirmed = true
            return true
        default:
            return false
        }
    }

    func windowWillClose(_ notification: Notification) {
        appDelegate?.documentWindowDidClose(self)
    }

    private func showError(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .critical
        alert.runModal()
    }
}
