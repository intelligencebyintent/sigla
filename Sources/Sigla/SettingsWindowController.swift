import AppKit
import Carbon.HIToolbox
import SiglaCore
import ServiceManagement

@MainActor
final class HotKeyRecorderButton: NSButton {
    var onCapture: ((HotKeyDescriptor) -> Void)?
    private var isRecording = false
    nonisolated(unsafe) private var monitor: Any?
    var descriptor: HotKeyDescriptor = .defaultNewWindow {
        didSet { updateLabel() }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        bezelStyle = .rounded
        font = NSFont.systemFont(ofSize: 13, weight: .medium)
        target = self
        action = #selector(toggleRecording)
        updateLabel()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    private func updateLabel() {
        if isRecording {
            title = "Press shortcut…"
        } else {
            title = descriptor.displayString
        }
    }

    @objc private func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        isRecording = true
        updateLabel()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isRecording else { return event }
            if event.keyCode == 53 && event.modifierFlags.intersection([.control, .option, .command, .shift]).isEmpty {
                // Escape cancels recording
                self.stopRecording()
                return nil
            }
            var carbonMods: UInt32 = 0
            let flags = event.modifierFlags
            if flags.contains(.command) { carbonMods |= HotKeyDescriptor.cmdFlag }
            if flags.contains(.shift) { carbonMods |= HotKeyDescriptor.shiftFlag }
            if flags.contains(.option) { carbonMods |= HotKeyDescriptor.optionFlag }
            if flags.contains(.control) { carbonMods |= HotKeyDescriptor.controlFlag }

            let candidate = HotKeyDescriptor(keyCode: UInt32(event.keyCode), modifiers: carbonMods)
            guard candidate.isValid else {
                NSSound.beep()
                return nil
            }
            self.descriptor = candidate
            self.stopRecording()
            self.onCapture?(candidate)
            return nil
        }
    }

    func stopRecording() {
        isRecording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        updateLabel()
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}

@MainActor
final class SettingsWindowController: NSWindowController {
    private weak var appDelegate: AppDelegate?
    private let recorder = HotKeyRecorderButton(frame: .zero)
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let defaultModeControl = NSSegmentedControl(labels: ["Formatted", "Textual"], trackingMode: .selectOne, target: nil, action: nil)
    private let appearanceControl = NSSegmentedControl(labels: ["System", "Light Paper", "Dark Ink"], trackingMode: .selectOne, target: nil, action: nil)
    private let menuBarCheckbox = NSButton(checkboxWithTitle: "Show Sigla icon in the menu bar", target: nil, action: nil)
    private let loginCheckbox = NSButton(checkboxWithTitle: "Open Sigla automatically at login", target: nil, action: nil)
    private let loginNoteLabel = NSTextField(wrappingLabelWithString: "")

    init(appDelegate: AppDelegate) {
        self.appDelegate = appDelegate
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 324),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Sigla Settings"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        buildUI()
        refreshValues()
        window.center()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    private func buildUI() {
        guard let contentView = window?.contentView else { return }

        let grid = NSStackView()
        grid.translatesAutoresizingMaskIntoConstraints = false
        grid.orientation = .vertical
        grid.alignment = .leading
        grid.spacing = 16
        contentView.addSubview(grid)

        // Row 1: Global hotkey
        let hkLabel = makeRowTitle("New Blank Window Hotkey")
        let hkRow = NSStackView()
        hkRow.orientation = .horizontal
        hkRow.spacing = 8
        recorder.widthAnchor.constraint(equalToConstant: 150).isActive = true
        recorder.onCapture = { [weak self] desc in
            guard let self, let app = self.appDelegate else { return }
            app.updateHotKey(desc)
            self.refreshHotKeyStatus()
        }
        let resetBtn = NSButton(title: "Reset", target: self, action: #selector(resetHotKey))
        resetBtn.bezelStyle = .rounded
        hkRow.addArrangedSubview(recorder)
        hkRow.addArrangedSubview(resetBtn)

        statusLabel.font = NSFont.systemFont(ofSize: 11.5)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.preferredMaxLayoutWidth = 404

        let hkStack = NSStackView(views: [hkLabel, hkRow, statusLabel])
        hkStack.orientation = .vertical
        hkStack.alignment = .leading
        hkStack.spacing = 5
        grid.addArrangedSubview(hkStack)

        grid.addArrangedSubview(makeSeparator(width: 412))

        // Row 2: Default View Mode
        let modeRow = NSStackView()
        modeRow.orientation = .horizontal
        modeRow.spacing = 12
        let modeLabel = makeRowTitle("Default View Mode")
        modeLabel.widthAnchor.constraint(equalToConstant: 165).isActive = true
        defaultModeControl.target = self
        defaultModeControl.action = #selector(changeDefaultMode)
        modeRow.addArrangedSubview(modeLabel)
        modeRow.addArrangedSubview(defaultModeControl)
        grid.addArrangedSubview(modeRow)

        // Row 3: Appearance
        let appRow = NSStackView()
        appRow.orientation = .horizontal
        appRow.spacing = 12
        let appLabel = makeRowTitle("Appearance")
        appLabel.widthAnchor.constraint(equalToConstant: 165).isActive = true
        appearanceControl.target = self
        appearanceControl.action = #selector(changeAppearance)
        appRow.addArrangedSubview(appLabel)
        appRow.addArrangedSubview(appearanceControl)
        grid.addArrangedSubview(appRow)

        grid.addArrangedSubview(makeSeparator(width: 412))

        // Row 4: Always-available options
        menuBarCheckbox.target = self
        menuBarCheckbox.action = #selector(toggleMenuBar)
        grid.addArrangedSubview(menuBarCheckbox)

        loginCheckbox.target = self
        loginCheckbox.action = #selector(toggleLaunchAtLogin)
        grid.addArrangedSubview(loginCheckbox)

        loginNoteLabel.font = NSFont.systemFont(ofSize: 11)
        loginNoteLabel.textColor = .tertiaryLabelColor
        loginNoteLabel.preferredMaxLayoutWidth = 404
        grid.addArrangedSubview(loginNoteLabel)

        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 22),
            grid.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 24),
            grid.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -24)
        ])
    }

    func refreshValues() {
        guard let app = appDelegate else { return }
        recorder.descriptor = app.hotKeyDescriptor
        refreshHotKeyStatus()
        defaultModeControl.selectedSegment = app.defaultViewMode == .formatted ? 0 : 1
        switch app.appearanceMode {
        case .system: appearanceControl.selectedSegment = 0
        case .light: appearanceControl.selectedSegment = 1
        case .dark: appearanceControl.selectedSegment = 2
        }
        menuBarCheckbox.state = app.showMenuBarIcon ? .on : .off
        if #available(macOS 13.0, *) {
            let status = SMAppService.mainApp.status
            loginCheckbox.state = (status == .enabled) ? .on : .off
            if status == .requiresApproval {
                loginNoteLabel.stringValue = "Approve Sigla in System Settings → General → Login Items."
            } else {
                loginNoteLabel.stringValue = "Keeps your hotkey and menu bar icon ready right after sign-in."
            }
        }
    }

    private func refreshHotKeyStatus() {
        guard let app = appDelegate else { return }
        statusLabel.stringValue = app.hotKeyManager.statusMessage
        statusLabel.textColor = (app.hotKeyManager.lastRegistrationStatus == noErr)
            ? NSColor.secondaryLabelColor
            : NSColor.systemRed
    }

    @objc private func resetHotKey() {
        guard let app = appDelegate else { return }
        recorder.stopRecording()
        recorder.descriptor = .defaultNewWindow
        app.updateHotKey(.defaultNewWindow)
        refreshHotKeyStatus()
    }

    @objc private func changeDefaultMode() {
        let mode: ViewMode = defaultModeControl.selectedSegment == 0 ? .formatted : .textual
        appDelegate?.defaultViewMode = mode
    }

    @objc private func changeAppearance() {
        let mode: AppearanceMode
        switch appearanceControl.selectedSegment {
        case 1: mode = .light
        case 2: mode = .dark
        default: mode = .system
        }
        appDelegate?.setAppearanceMode(mode)
    }

    @objc private func toggleMenuBar() {
        appDelegate?.setShowMenuBarIcon(menuBarCheckbox.state == .on)
    }

    @objc private func toggleLaunchAtLogin() {
        let enable = (loginCheckbox.state == .on)
        do {
            if enable {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshValues()
        } catch {
            loginCheckbox.state = enable ? .off : .on
            loginNoteLabel.stringValue = "Couldn't update Login Items: \(error.localizedDescription)"
            loginNoteLabel.textColor = .systemRed
        }
    }

    private func makeRowTitle(_ text: String) -> NSTextField {
        let lbl = NSTextField(labelWithString: text)
        lbl.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        return lbl
    }

    private func makeSeparator(width: CGFloat) -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        box.widthAnchor.constraint(equalToConstant: width).isActive = true
        return box
    }
}
