import AppKit

/// Shows the browser menu at the mouse pointer for one or more links.
@MainActor
final class Picker: NSObject {
    var onEditConfig: () -> Void = {}
    /// Called with the freshly loaded config each time the menu opens.
    var onConfigLoaded: (Config) -> Void = { _ in }

    private var pending: [URL] = []
    private var current: [URL] = []
    private var choices: [ResolvedBrowser] = []
    private var isShowing = false
    private var launched = false
    private var iconCache: [String: NSImage] = [:]

    /// Links clicked in other apps. `modifiers` are the keys held when the link arrived:
    /// unless they satisfy `show_menu`, the link goes straight to `default_browser`.
    func handleClicked(_ urls: [URL], modifiers: NSEvent.ModifierFlags) {
        guard !urls.isEmpty else { return }
        let held = describe(modifiers)
        if let (config, res) = try? loadConfig(),
           !config.settings.showMenu.isSatisfied(by: modifiers),
           let target = res.defaultBrowser {
            log("link \(urls.map(\.absoluteString)) keys=[\(held)] show_menu=\(config.settings.showMenu.rawValue) → \(target.title)")
            Launcher.open(urls, with: target)
            return
        }
        log("link \(urls.map(\.absoluteString)) keys=[\(held)] → menu")
        enqueue(urls)
    }

    private func describe(_ flags: NSEvent.ModifierFlags) -> String {
        [(NSEvent.ModifierFlags.command, "⌘"), (.option, "⌥"), (.shift, "⇧"), (.control, "⌃")]
            .filter { flags.contains($0.0) }.map(\.1).joined()
    }

    /// Always shows the menu (Services, clipboard, command line).
    func enqueue(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        pending += urls
        DispatchQueue.main.async { [weak self] in self?.showNext() }
    }

    private func loadConfig() throws -> (Config, Resolution) {
        try ConfigStore.ensureExists()
        let (config, _) = try ConfigStore.load()
        onConfigLoaded(config)
        return (config, Resolver.resolve(config))
    }

    private func showNext() {
        guard !isShowing, !pending.isEmpty else { return }
        current = pending
        pending = []
        isShowing = true
        launched = false

        let menu = buildMenu()
        if #available(macOS 14, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)

        isShowing = false
        // Cancelled or copied: give focus back to the app the link came from.
        if !launched { log("menu closed without opening a browser"); NSApp.hide(nil) }
        if !pending.isEmpty {
            DispatchQueue.main.async { [weak self] in self?.showNext() }
        }
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        do {
            let (config, res) = try loadConfig()
            choices = res.browsers

            if config.settings.showURL {
                menu.addItem(header(summary(of: current)))
                menu.addItem(.separator())
            }
            if choices.isEmpty {
                menu.addItem(header("No browsers configured"))
            }
            for (i, browser) in choices.enumerated() {
                let item = NSMenuItem(title: browser.title, action: #selector(pick(_:)), keyEquivalent: browser.key ?? "")
                item.keyEquivalentModifierMask = []
                item.target = self
                item.tag = i
                item.image = icon(for: browser)
                menu.addItem(item)
            }
        } catch {
            choices = []
            menu.addItem(header("Config error: \(error.localizedDescription)"))
            menu.addItem(.separator())
            let edit = NSMenuItem(title: "Edit Config…", action: #selector(editConfig), keyEquivalent: "")
            edit.target = self
            menu.addItem(edit)
        }

        menu.addItem(.separator())
        let copy = NSMenuItem(title: current.count > 1 ? "Copy Links" : "Copy Link",
                              action: #selector(copyLinks), keyEquivalent: "c")
        copy.keyEquivalentModifierMask = [.command]
        copy.target = self
        menu.addItem(copy)
        return menu
    }

    @objc private func pick(_ sender: NSMenuItem) {
        guard choices.indices.contains(sender.tag) else { return }
        log("picked \(choices[sender.tag].title)")
        launched = true
        Launcher.open(current, with: choices[sender.tag])
    }

    @objc private func copyLinks() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(current.map(\.absoluteString).joined(separator: "\n"), forType: .string)
    }

    @objc private func editConfig() { onEditConfig() }

    // MARK: - Presentation

    private func header(_ text: String) -> NSMenuItem {
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        item.attributedTitle = NSAttributedString(string: text, attributes: [
            .font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
        ])
        item.isEnabled = false
        return item
    }

    private func summary(of urls: [URL]) -> String {
        guard urls.count == 1, let url = urls.first else { return "\(urls.count) links" }
        var text = (url.host ?? url.absoluteString) + url.path
        if text.hasSuffix("/") { text.removeLast() }
        if let q = url.query, !q.isEmpty { text += "?" + q }
        let limit = 60
        guard text.count > limit else { return text }
        return String(text.prefix(limit - 21)) + "…" + String(text.suffix(20))
    }

    private func icon(for browser: ResolvedBrowser) -> NSImage {
        let cacheKey = browser.picture?.path ?? browser.appURL.path
        if let cached = iconCache[cacheKey] { return cached }

        let size = NSSize(width: 16, height: 16)
        let image: NSImage
        if let pictureURL = browser.picture, let picture = NSImage(contentsOf: pictureURL) {
            image = NSImage(size: size, flipped: false) { rect in
                NSBezierPath(ovalIn: rect).addClip()
                picture.draw(in: rect)
                return true
            }
        } else {
            image = NSWorkspace.shared.icon(forFile: browser.appURL.path)
            image.size = size
        }
        iconCache[cacheKey] = image
        return image
    }
}
