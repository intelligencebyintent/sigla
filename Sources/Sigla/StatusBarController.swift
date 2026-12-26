import AppKit
import SiglaCore

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private weak var appDelegate: AppDelegate?

    init(appDelegate: AppDelegate) {
        self.appDelegate = appDelegate
        super.init()
    }

    func setVisible(_ visible: Bool) {
        if visible {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
                if let button = item.button {
                    button.image = Self.makeMenuBarIcon()
                    button.image?.isTemplate = true
                    button.toolTip = "Sigla — Quick Markdown"
                }
                let menu = NSMenu()
                menu.delegate = self
                item.menu = menu
                statusItem = item
            }
        } else {
            if let item = statusItem {
                NSStatusBar.system.removeStatusItem(item)
                statusItem = nil
            }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let app = appDelegate else { return }

        let newWinItem = NSMenuItem(
            title: "New Blank Window",
            action: #selector(AppDelegate.newBlankWindowFromStatusBar(_:)),
            keyEquivalent: ""
        )
        newWinItem.target = app
        if let desc = app.hotKeyManager.currentDescriptor {
            newWinItem.title = "New Blank Window   \(desc.displayString)"
        }
        menu.addItem(newWinItem)

        let openItem = NSMenuItem(
            title: "Open Markdown File…",
            action: #selector(AppDelegate.openDocument(_:)),
            keyEquivalent: ""
        )
        openItem.target = app
        menu.addItem(openItem)

        let recentItem = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
        let recentSub = NSMenu(title: "Open Recent")
        app.populateRecentFilesMenu(recentSub)
        recentItem.submenu = recentSub
        menu.addItem(recentItem)

        menu.addItem(.separator())

        let activeMode = app.activeDocumentController?.currentViewMode ?? app.defaultViewMode

        let formattedItem = NSMenuItem(
            title: "Formatted View",
            action: #selector(AppDelegate.selectFormattedMode(_:)),
            keyEquivalent: ""
        )
        formattedItem.target = app
        formattedItem.state = (activeMode == .formatted) ? .on : .off
        menu.addItem(formattedItem)

        let textualItem = NSMenuItem(
            title: "Textual View (Raw Markdown)",
            action: #selector(AppDelegate.selectTextualMode(_:)),
            keyEquivalent: ""
        )
        textualItem.target = app
        textualItem.state = (activeMode == .textual) ? .on : .off
        menu.addItem(textualItem)

        menu.addItem(.separator())

        if !app.documentControllers.isEmpty {
            let showAll = NSMenuItem(
                title: "Bring Windows to Front",
                action: #selector(AppDelegate.bringAllWindowsForward(_:)),
                keyEquivalent: ""
            )
            showAll.target = app
            menu.addItem(showAll)
        }

        let settingsItem = NSMenuItem(
            title: "Settings & Hotkey…",
            action: #selector(AppDelegate.showSettings(_:)),
            keyEquivalent: ""
        )
        settingsItem.target = app
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit Sigla",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: ""
        )
        menu.addItem(quitItem)
    }

    static func makeMenuBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            let rect = NSRect(x: 1.5, y: 2.5, width: 15, height: 13)
            let box = NSBezierPath(roundedRect: rect, xRadius: 2.6, yRadius: 2.6)
            NSColor.black.setStroke()
            box.lineWidth = 1.4
            box.stroke()

            // Minimal crisp "M" stroke on left
            let m = NSBezierPath()
            m.move(to: NSPoint(x: 4.3, y: 5.7))
            m.line(to: NSPoint(x: 4.3, y: 12.1))
            m.line(to: NSPoint(x: 6.7, y: 8.8))
            m.line(to: NSPoint(x: 9.1, y: 12.1))
            m.line(to: NSPoint(x: 9.1, y: 5.7))
            m.lineWidth = 1.45
            m.lineCapStyle = .round
            m.lineJoinStyle = .round
            m.stroke()

            // Minimal crisp down arrow on right
            let arrow = NSBezierPath()
            arrow.move(to: NSPoint(x: 12.5, y: 12.0))
            arrow.line(to: NSPoint(x: 12.5, y: 6.1))
            arrow.move(to: NSPoint(x: 10.8, y: 7.9))
            arrow.line(to: NSPoint(x: 12.5, y: 5.9))
            arrow.line(to: NSPoint(x: 14.2, y: 7.9))
            arrow.lineWidth = 1.35
            arrow.lineCapStyle = .round
            arrow.lineJoinStyle = .round
            arrow.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }
}
