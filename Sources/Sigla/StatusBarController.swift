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
            // Crisp dog-eared sheet with a bold New York serif "S" monogram for Sigla.
            let sheet = NSBezierPath()
            sheet.move(to: NSPoint(x: 4.5, y: 1.75))
            sheet.line(to: NSPoint(x: 13.5, y: 1.75))
            sheet.curve(to: NSPoint(x: 15.2, y: 3.45), controlPoint1: NSPoint(x: 15.2, y: 1.75), controlPoint2: NSPoint(x: 15.2, y: 1.75))
            sheet.line(to: NSPoint(x: 15.2, y: 12.7))
            sheet.line(to: NSPoint(x: 11.7, y: 16.2))
            sheet.line(to: NSPoint(x: 4.5, y: 16.2))
            sheet.curve(to: NSPoint(x: 2.8, y: 14.5), controlPoint1: NSPoint(x: 2.8, y: 16.2), controlPoint2: NSPoint(x: 2.8, y: 16.2))
            sheet.line(to: NSPoint(x: 2.8, y: 3.45))
            sheet.curve(to: NSPoint(x: 4.5, y: 1.75), controlPoint1: NSPoint(x: 2.8, y: 1.75), controlPoint2: NSPoint(x: 2.8, y: 1.75))
            sheet.close()
            NSColor.black.setStroke()
            sheet.lineWidth = 1.35
            sheet.lineJoinStyle = .round
            sheet.stroke()

            let base = NSFont.systemFont(ofSize: 10.8, weight: .bold)
            let desc = base.fontDescriptor.withDesign(.serif) ?? base.fontDescriptor
            let font = NSFont(descriptor: desc, size: 10.8) ?? base
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.black
            ]
            let glyph = "S" as NSString
            let sz = glyph.size(withAttributes: attrs)
            glyph.draw(at: NSPoint(x: (18 - sz.width) / 2 - 0.15, y: (18 - sz.height) / 2 - 0.15), withAttributes: attrs)
            return true
        }
        image.isTemplate = true
        return image
    }
}
