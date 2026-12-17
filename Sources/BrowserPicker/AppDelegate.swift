import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let picker = Picker()
    private var serviceProvider: ServiceProvider?
    private var statusItem: NSStatusItem?
    private var defaultBrowserItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        do { try ConfigStore.ensureExists() } catch { log("cannot create config: \(error.localizedDescription)") }

        picker.onEditConfig = { [weak self] in self?.editConfig() }
        picker.onConfigLoaded = { [weak self] config in self?.setStatusItemVisible(config.settings.menuBarIcon) }

        // Right-click → Services → "Open in Browser Picker"
        let provider = ServiceProvider(picker: picker)
        serviceProvider = provider
        NSApp.servicesProvider = provider
        NSUpdateDynamicServices()

        let config = try? ConfigStore.load().0
        setStatusItemVisible(config?.settings.menuBarIcon ?? true)

        // Links passed on the command line, e.g. `BrowserPicker https://example.com` (handy for testing).
        let argURLs = CommandLine.arguments.dropFirst().compactMap(URLParsing.webURL)
        picker.enqueue(argURLs)
    }

    /// Links clicked anywhere, once Browser Picker is the default browser.
    func application(_ application: NSApplication, open urls: [URL]) {
        // Read the modifier keys first thing, while ⌘ from a ⌘-click is most likely still down.
        picker.handleClicked(urls, modifiers: NSEvent.modifierFlags)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        log("reopen (menu bar icon \(statusItem == nil ? "hidden" : "shown"))")
        // With the menu bar icon hidden, opening the app again (Spotlight, Finder)
        // shows its menu at the pointer instead.
        if statusItem == nil {
            DispatchQueue.main.async { [weak self] in self?.popUpStatusMenu() }
        }
        return false
    }

    private func popUpStatusMenu() {
        if #available(macOS 14, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        log("showing app menu at \(NSEvent.mouseLocation), active=\(NSApp.isActive)")
        let picked = buildStatusMenu().popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        log("app menu closed, picked=\(picked)")
        if !picked { NSApp.hide(nil) }
    }

    // MARK: - Menu bar

    private func setStatusItemVisible(_ visible: Bool) {
        if visible, statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = NSImage(systemSymbolName: "globe", accessibilityDescription: "Browser Picker")
            item.menu = buildStatusMenu()
            statusItem = item
        } else if !visible, let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    private func buildStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        let title = NSMenuItem(title: "Browser Picker", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())
        menu.addItem(item("Open Link from Clipboard", #selector(openFromClipboard)))
        menu.addItem(.separator())
        menu.addItem(item("Edit Config…", #selector(editConfig)))
        menu.addItem(item("Show Config in Finder", #selector(revealConfig)))
        menu.addItem(item("Check Config", #selector(checkConfig)))
        menu.addItem(.separator())
        let def = item("Set as Default Browser", #selector(setDefaultBrowser))
        defaultBrowserItem = def
        menu.addItem(def)
        menu.addItem(.separator())
        menu.addItem(item("Quit Browser Picker", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))
        return menu
    }

    private func item(_ title: String, _ action: Selector, key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target ?? self
        return item
    }

    func menuWillOpen(_ menu: NSMenu) {
        let isDefault = isDefaultBrowser()
        defaultBrowserItem?.title = isDefault ? "Default Browser" : "Set as Default Browser"
        defaultBrowserItem?.state = isDefault ? .on : .off
    }

    // MARK: - Actions

    @objc private func openFromClipboard() {
        let urls = URLParsing.urls(from: .general)
        if urls.isEmpty {
            alert("No link on the clipboard", "Copy a link first, then try again.")
        } else {
            picker.enqueue(urls)
        }
    }

    @objc func editConfig() {
        try? ConfigStore.ensureExists()
        let url = ConfigStore.fileURL
        if NSWorkspace.shared.urlForApplication(toOpen: url) != nil {
            NSWorkspace.shared.open(url)
        } else {
            let textEdit = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
            NSWorkspace.shared.open([url], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    @objc private func revealConfig() {
        try? ConfigStore.ensureExists()
        NSWorkspace.shared.activateFileViewerSelecting([ConfigStore.fileURL])
    }

    @objc private func checkConfig() {
        do {
            let (config, lint) = try ConfigStore.load()
            let res = Resolver.resolve(config)
            var lines = res.browsers.map { "\($0.key.map { "[\($0)] " } ?? "")\($0.title)" }
            if lines.isEmpty { lines = ["No browsers configured."] }
            lines = ["Menu \(menuBehavior(config, res)).", ""] + lines
            let warnings = lint + res.warnings
            if !warnings.isEmpty { lines += ["", "Warnings:"] + warnings.map { "• \($0)" } }
            alert(warnings.isEmpty ? "Config OK" : "Config loaded with warnings", lines.joined(separator: "\n"))
        } catch {
            alert("Config error", error.localizedDescription)
        }
    }

    @objc private func setDefaultBrowser() {
        let app = Bundle.main.bundleURL
        // macOS asks the user to confirm the change.
        NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: "http") { error in
            if let error {
                Task { @MainActor in self.alert("Could not set default browser", error.localizedDescription) }
                return
            }
            NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: "https") { error in
                if let error { log("https handler: \(error.localizedDescription)") }
            }
        }
    }

    private func isDefaultBrowser() -> Bool {
        guard let handler = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!) else {
            return false
        }
        return Bundle(url: handler)?.bundleIdentifier == Bundle.main.bundleIdentifier
    }

    private func alert(_ title: String, _ text: String) {
        if #available(macOS 14, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}

/// Backs the "Open in Browser Picker" item in the right-click → Services menu (see NSServices in Info.plist).
@MainActor
final class ServiceProvider: NSObject {
    private let picker: Picker

    init(picker: Picker) { self.picker = picker }

    @objc(openURL:userData:error:)
    func openURL(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = URLParsing.urls(from: pboard)
        guard !urls.isEmpty else {
            error.pointee = "No link found in the selection." as NSString
            return
        }
        picker.enqueue(urls)
    }
}
