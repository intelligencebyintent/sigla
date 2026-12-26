import AppKit

@MainActor
enum MainMenuBuilder {
    static func build(appDelegate: AppDelegate) -> NSMenu {
        let mainMenu = NSMenu()

        // App menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Sigla")
        appMenu.addItem(withTitle: "About Sigla", action: #selector(AppDelegate.showAbout(_:)), keyEquivalent: "").target = appDelegate
        appMenu.addItem(.separator())
        let settingsItem = appMenu.addItem(withTitle: "Settings & Hotkey…", action: #selector(AppDelegate.showSettings(_:)), keyEquivalent: ",")
        settingsItem.target = appDelegate
        appMenu.addItem(.separator())
        let servicesItem = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        let servicesMenu = NSMenu(title: "Services")
        servicesItem.submenu = servicesMenu
        NSApp.servicesMenu = servicesMenu
        appMenu.addItem(servicesItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Sigla", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Sigla", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // File menu
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "New Window", action: #selector(AppDelegate.newBlankWindow(_:)), keyEquivalent: "n").target = appDelegate
        fileMenu.addItem(withTitle: "Open…", action: #selector(AppDelegate.openDocument(_:)), keyEquivalent: "o").target = appDelegate
        let recentMenuItem = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
        let recentMenu = NSMenu(title: "Open Recent")
        recentMenu.delegate = appDelegate
        recentMenuItem.submenu = recentMenu
        fileMenu.addItem(recentMenuItem)
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenu.addItem(withTitle: "Save", action: #selector(AppDelegate.saveActiveDocument(_:)), keyEquivalent: "s").target = appDelegate
        let saveAs = fileMenu.addItem(withTitle: "Save As…", action: #selector(AppDelegate.saveActiveDocumentAs(_:)), keyEquivalent: "S")
        saveAs.keyEquivalentModifierMask = [.command, .shift]
        saveAs.target = appDelegate
        fileMenu.addItem(.separator())
        let exportMenuItem = NSMenuItem(title: "Export", action: nil, keyEquivalent: "")
        let exportMenu = NSMenu(title: "Export")
        exportMenu.addItem(withTitle: "Export as HTML…", action: #selector(AppDelegate.exportActiveHTML(_:)), keyEquivalent: "").target = appDelegate
        exportMenu.addItem(withTitle: "Export as PDF…", action: #selector(AppDelegate.exportActivePDF(_:)), keyEquivalent: "").target = appDelegate
        exportMenuItem.submenu = exportMenu
        fileMenu.addItem(exportMenuItem)
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // Edit menu
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        let copyRTF = editMenu.addItem(withTitle: "Copy as Rich Text", action: #selector(AppDelegate.copyActiveRichText(_:)), keyEquivalent: "c")
        copyRTF.keyEquivalentModifierMask = [.command, .option]
        copyRTF.target = appDelegate
        let copyHTML = editMenu.addItem(withTitle: "Copy as HTML", action: #selector(AppDelegate.copyActiveHTML(_:)), keyEquivalent: "C")
        copyHTML.keyEquivalentModifierMask = [.command, .option, .shift]
        copyHTML.target = appDelegate
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Delete", action: #selector(NSText.delete(_:)), keyEquivalent: "")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        let findItem = editMenu.addItem(withTitle: "Find…", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "f")
        findItem.tag = Int(NSFindPanelAction.showFindPanel.rawValue)
        let findNext = editMenu.addItem(withTitle: "Find Next", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "g")
        findNext.tag = Int(NSFindPanelAction.next.rawValue)
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // View menu — prominent Markdown toggle!
        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        viewMenu.delegate = appDelegate
        let toggleItem = viewMenu.addItem(withTitle: "Toggle Formatted / Textual", action: #selector(AppDelegate.toggleViewMode(_:)), keyEquivalent: "e")
        toggleItem.target = appDelegate
        viewMenu.addItem(.separator())
        let fmtItem = viewMenu.addItem(withTitle: "Formatted View", action: #selector(AppDelegate.selectFormattedMode(_:)), keyEquivalent: "1")
        fmtItem.tag = 101
        fmtItem.target = appDelegate
        let txtItem = viewMenu.addItem(withTitle: "Textual View (Raw Markdown)", action: #selector(AppDelegate.selectTextualMode(_:)), keyEquivalent: "2")
        txtItem.tag = 102
        txtItem.target = appDelegate
        viewMenu.addItem(.separator())

        let appearanceMenuItem = NSMenuItem(title: "Appearance", action: nil, keyEquivalent: "")
        let appearanceMenu = NSMenu(title: "Appearance")
        let sysApp = appearanceMenu.addItem(withTitle: "Match System", action: #selector(AppDelegate.selectAppearanceSystem(_:)), keyEquivalent: "")
        sysApp.tag = 201; sysApp.target = appDelegate
        let lightApp = appearanceMenu.addItem(withTitle: "Light Paper", action: #selector(AppDelegate.selectAppearanceLight(_:)), keyEquivalent: "")
        lightApp.tag = 202; lightApp.target = appDelegate
        let darkApp = appearanceMenu.addItem(withTitle: "Dark Ink", action: #selector(AppDelegate.selectAppearanceDark(_:)), keyEquivalent: "")
        darkApp.tag = 203; darkApp.target = appDelegate
        appearanceMenuItem.submenu = appearanceMenu
        viewMenu.addItem(appearanceMenuItem)

        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "Larger Text", action: #selector(AppDelegate.increaseFontSize(_:)), keyEquivalent: "+").target = appDelegate
        viewMenu.addItem(withTitle: "Smaller Text", action: #selector(AppDelegate.decreaseFontSize(_:)), keyEquivalent: "-").target = appDelegate
        viewMenu.addItem(withTitle: "Actual Size", action: #selector(AppDelegate.resetFontSize(_:)), keyEquivalent: "0").target = appDelegate
        viewMenu.addItem(.separator())
        let fs = viewMenu.addItem(withTitle: "Toggle Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fs.keyEquivalentModifierMask = [.command, .control]
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        // Window menu
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowMenuItem.submenu = windowMenu
        NSApp.windowsMenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        return mainMenu
    }
}
