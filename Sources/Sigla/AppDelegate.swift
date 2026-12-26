import AppKit
import SiglaCore
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private enum DefaultsKey {
        static let defaultViewMode = "sigla.defaultViewMode"
        static let appearanceMode = "sigla.appearanceMode"
        static let showMenuBarIcon = "sigla.showMenuBarIcon"
        static let hotKeyData = "sigla.hotKeyDescriptor"
    }

    let hotKeyManager = GlobalHotKeyManager()
    let recentFilesManager = RecentFilesManager()
    private(set) lazy var statusBarController = StatusBarController(appDelegate: self)
    private var settingsController: SettingsWindowController?
    private(set) var documentControllers: [DocumentWindowController] = []
    private var openedFileDuringLaunch = false

    var defaultViewMode: ViewMode {
        get {
            let raw = UserDefaults.standard.string(forKey: DefaultsKey.defaultViewMode) ?? ViewMode.formatted.rawValue
            return ViewMode(rawValue: raw) ?? .formatted
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: DefaultsKey.defaultViewMode)
        }
    }

    var appearanceMode: AppearanceMode {
        get {
            let raw = UserDefaults.standard.string(forKey: DefaultsKey.appearanceMode) ?? AppearanceMode.system.rawValue
            return AppearanceMode(rawValue: raw) ?? .system
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: DefaultsKey.appearanceMode)
        }
    }

    var showMenuBarIcon: Bool {
        get {
            if UserDefaults.standard.object(forKey: DefaultsKey.showMenuBarIcon) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: DefaultsKey.showMenuBarIcon)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: DefaultsKey.showMenuBarIcon)
        }
    }

    var hotKeyDescriptor: HotKeyDescriptor {
        get {
            if let data = UserDefaults.standard.data(forKey: DefaultsKey.hotKeyData),
               let desc = try? JSONDecoder().decode(HotKeyDescriptor.self, from: data) {
                return desc
            }
            return .defaultNewWindow
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: DefaultsKey.hotKeyData)
            }
        }
    }

    var activeDocumentController: DocumentWindowController? {
        guard let keyWin = NSApp.keyWindow else {
            return documentControllers.last
        }
        return documentControllers.first { $0.window === keyWin } ?? documentControllers.last
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenuBuilder.build(appDelegate: self)

        // Support optional command-line file open, mode, and appearance flags.
        let args = CommandLine.arguments
        #if DEBUG
        let isSnapshot = args.contains("--snapshot")
        #else
        let isSnapshot = false
        #endif
        if !isSnapshot {
            // Register global hotkey (default ⌃⌥M)
            hotKeyManager.onTrigger = { [weak self] in
                self?.handleGlobalHotKey()
            }
            hotKeyManager.register(hotKeyDescriptor)
            // Menu bar status extra so Sigla stays always accessible
            statusBarController.setVisible(showMenuBarIcon)
        }

        if let fileIdx = args.firstIndex(of: "--open"), fileIdx + 1 < args.count {
            let url = URL(fileURLWithPath: args[fileIdx + 1])
            openedFileDuringLaunch = true
            openFile(at: url, activate: !isSnapshot, recordRecent: !isSnapshot)
        }
        // Default behavior: opening the app automatically opens a blank new window!
        if !openedFileDuringLaunch && documentControllers.isEmpty {
            openNewBlankWindow(forceNew: true, activate: !isSnapshot)
        }
        if let modeIdx = args.firstIndex(of: "--mode"), modeIdx + 1 < args.count {
            if let mode = ViewMode(rawValue: args[modeIdx + 1]) {
                activeDocumentController?.setViewMode(mode)
            }
        }
        if let appIdx = args.firstIndex(of: "--appearance"), appIdx + 1 < args.count {
            if let appMode = AppearanceMode(rawValue: args[appIdx + 1]) {
                activeDocumentController?.applyAppearanceMode(appMode)
            }
        }

        #if DEBUG
        if let snapIdx = args.firstIndex(of: "--snapshot"), snapIdx + 1 < args.count {
            let outPath = args[snapIdx + 1]
            let heightArg: CGFloat? = args.firstIndex(of: "--height").flatMap { i in
                (i + 1 < args.count) ? Double(args[i + 1]).map { CGFloat($0) } : nil
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.captureSnapshot(to: outPath, customHeight: heightArg)
                NSApp.terminate(nil)
            }
            return
        }
        #endif

        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        openedFileDuringLaunch = true
        for url in urls {
            openFile(at: url)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            openNewBlankWindow(forceNew: true)
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep Sigla alive in the menu bar so the global hotkey works anytime!
        return !showMenuBarIcon
    }

    // MARK: - Window & Hotkey Management

    private func handleGlobalHotKey() {
        NSApp.activate(ignoringOtherApps: true)
        // If there's already an untouched blank window, bring it forward cleanly; otherwise open a fresh blank window.
        if let existingBlank = documentControllers.first(where: { $0.isBlankUntouched }) {
            existingBlank.focusEditor()
        } else {
            openNewBlankWindow(forceNew: true)
        }
    }

    func openNewBlankWindow(forceNew: Bool, activate: Bool = true) {
        if !forceNew, let existingBlank = documentControllers.first(where: { $0.isBlankUntouched }) {
            if activate { existingBlank.focusEditor() }
            return
        }
        let origin = documentControllers.last?.window.map { win in
            NSPoint(x: win.frame.minX, y: win.frame.maxY)
        }
        let controller = DocumentWindowController(
            appDelegate: self,
            initialMode: defaultViewMode,
            appearanceMode: appearanceMode,
            cascadeFrom: origin
        )
        documentControllers.append(controller)
        if activate {
            controller.focusEditor()
            NSApp.activate(ignoringOtherApps: true)
        } else {
            controller.window?.orderBack(nil)
            controller.window?.contentView?.layoutSubtreeIfNeeded()
        }
    }

    func openFile(at url: URL, activate: Bool = true, recordRecent: Bool = true) {
        if let existing = documentControllers.first(where: { $0.fileURL?.standardizedFileURL == url.standardizedFileURL }) {
            if recordRecent {
                noteRecentFile(url)
            }
            if activate { existing.focusEditor() }
            return
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            recentFilesManager.remove(url)
            let alert = NSAlert()
            alert.messageText = "File Not Found"
            alert.informativeText = "\"\(url.lastPathComponent)\" could not be found at \(url.path). It has been removed from Open Recent."
            alert.alertStyle = .warning
            alert.runModal()
            return
        }
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let origin = documentControllers.last?.window.map { win in
            NSPoint(x: win.frame.minX, y: win.frame.maxY)
        }
        let controller = DocumentWindowController(
            appDelegate: self,
            initialMode: defaultViewMode,
            appearanceMode: appearanceMode,
            fileURL: url,
            initialText: text,
            cascadeFrom: origin
        )
        documentControllers.append(controller)
        if recordRecent {
            noteRecentFile(url)
        }
        if activate {
            controller.focusEditor()
            NSApp.activate(ignoringOtherApps: true)
        } else {
            controller.window?.orderBack(nil)
            controller.window?.contentView?.layoutSubtreeIfNeeded()
        }
    }

    func noteRecentFile(_ url: URL) {
        recentFilesManager.add(url)
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
    }

    func populateRecentFilesMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        let items = recentFilesManager.entries(pruneMissing: true)
        if items.isEmpty {
            let empty = NSMenuItem(title: "No Recent Files", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
            return
        }
        for entry in items {
            let item = NSMenuItem(
                title: entry.displayTitle,
                action: #selector(openRecentMenuItem(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = entry.url
            item.toolTip = entry.fullPath
            let icon = NSWorkspace.shared.icon(forFile: entry.fullPath)
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let clearItem = NSMenuItem(
            title: "Clear Menu",
            action: #selector(clearRecentFiles(_:)),
            keyEquivalent: ""
        )
        clearItem.target = self
        menu.addItem(clearItem)
    }

    #if DEBUG
    private func captureSnapshot(to path: String, customHeight: CGFloat?) {
        guard let ctrl = activeDocumentController, let window = ctrl.window, let view = window.contentView else { return }
        if let h = customHeight {
            window.setContentSize(NSSize(width: 920, height: h))
        }
        view.layoutSubtreeIfNeeded()
        ctrl.editorView.applyStylingAndLayout()
        view.layoutSubtreeIfNeeded()
        ctrl.editorView.layoutManager.ensureLayout(for: ctrl.editorView.textView.textContainer!)
        view.displayIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }
    #endif

    func documentWindowDidClose(_ controller: DocumentWindowController) {
        documentControllers.removeAll { $0 === controller }
    }

    func updateHotKey(_ descriptor: HotKeyDescriptor) {
        hotKeyDescriptor = descriptor
        hotKeyManager.register(descriptor)
        for ctrl in documentControllers {
            ctrl.updateHotKeyHint(descriptor.displayString)
        }
    }

    func setAppearanceMode(_ mode: AppearanceMode) {
        appearanceMode = mode
        for ctrl in documentControllers {
            ctrl.applyAppearanceMode(mode)
        }
    }

    func setShowMenuBarIcon(_ visible: Bool) {
        showMenuBarIcon = visible
        statusBarController.setVisible(visible)
    }

    // MARK: - Menu Validation

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu.title == "Open Recent" {
            populateRecentFilesMenu(menu)
            return
        }
        guard menu.title == "View" else { return }
        let mode = activeDocumentController?.currentViewMode ?? defaultViewMode
        menu.item(withTag: 101)?.state = (mode == .formatted) ? .on : .off
        menu.item(withTag: 102)?.state = (mode == .textual) ? .on : .off

        if let appSub = menu.item(withTitle: "Appearance")?.submenu {
            appSub.item(withTag: 201)?.state = (appearanceMode == .system) ? .on : .off
            appSub.item(withTag: 202)?.state = (appearanceMode == .light) ? .on : .off
            appSub.item(withTag: 203)?.state = (appearanceMode == .dark) ? .on : .off
        }
    }

    // MARK: - Menu Actions

    @objc func newBlankWindow(_ sender: Any?) {
        openNewBlankWindow(forceNew: true)
    }

    @objc func newBlankWindowFromStatusBar(_ sender: Any?) {
        openNewBlankWindow(forceNew: true)
    }

    @objc func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [
            UTType(filenameExtension: "md") ?? .plainText,
            UTType(filenameExtension: "markdown") ?? .plainText,
            .plainText
        ]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK {
            for url in panel.urls {
                openFile(at: url)
            }
        }
    }

    @objc func openRecentMenuItem(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        openFile(at: url, activate: true, recordRecent: true)
    }

    @objc func clearRecentFiles(_ sender: Any?) {
        recentFilesManager.clear()
        NSDocumentController.shared.clearRecentDocuments(sender)
    }

    @objc func saveActiveDocument(_ sender: Any?) {
        activeDocumentController?.saveDocument(forceSaveAs: false)
    }

    @objc func saveActiveDocumentAs(_ sender: Any?) {
        activeDocumentController?.saveDocument(forceSaveAs: true)
    }

    @objc func exportActiveHTML(_ sender: Any?) {
        activeDocumentController?.exportHTML()
    }

    @objc func exportActivePDF(_ sender: Any?) {
        activeDocumentController?.exportPDF()
    }

    @objc func copyActiveRichText(_ sender: Any?) {
        activeDocumentController?.copyAsRichText()
    }

    @objc func copyActiveHTML(_ sender: Any?) {
        activeDocumentController?.copyAsHTML()
    }

    @objc func toggleViewMode(_ sender: Any?) {
        if let active = activeDocumentController {
            active.toggleViewMode()
        } else {
            defaultViewMode = (defaultViewMode == .formatted) ? .textual : .formatted
        }
    }

    @objc func selectFormattedMode(_ sender: Any?) {
        if let active = activeDocumentController {
            active.setViewMode(.formatted)
        } else {
            defaultViewMode = .formatted
        }
    }

    @objc func selectTextualMode(_ sender: Any?) {
        if let active = activeDocumentController {
            active.setViewMode(.textual)
        } else {
            defaultViewMode = .textual
        }
    }

    @objc func selectAppearanceSystem(_ sender: Any?) { setAppearanceMode(.system) }
    @objc func selectAppearanceLight(_ sender: Any?) { setAppearanceMode(.light) }
    @objc func selectAppearanceDark(_ sender: Any?) { setAppearanceMode(.dark) }

    @objc func increaseFontSize(_ sender: Any?) { activeDocumentController?.editorView.adjustFontSize(delta: 1.5) }
    @objc func decreaseFontSize(_ sender: Any?) { activeDocumentController?.editorView.adjustFontSize(delta: -1.5) }
    @objc func resetFontSize(_ sender: Any?) { activeDocumentController?.editorView.resetFontSize() }

    @objc func bringAllWindowsForward(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)
        for ctrl in documentControllers {
            ctrl.window?.makeKeyAndOrderFront(nil)
        }
    }

    @objc func showSettings(_ sender: Any?) {
        if settingsController == nil {
            settingsController = SettingsWindowController(appDelegate: self)
        }
        settingsController?.refreshValues()
        settingsController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func showAbout(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "Sigla"
        let hk = hotKeyManager.currentDescriptor?.displayString ?? hotKeyDescriptor.displayString
        alert.informativeText = """
        Version 1.0 (MIT License)

        A fast, local-first Markdown scratchpad for macOS.

        • Toggle Formatted / Textual: ⌘E
        • New Blank Window (global): \(hk)
        • Save Markdown: ⌘S / ⇧⌘S
        """
        alert.alertStyle = .informational
        alert.runModal()
    }
}
