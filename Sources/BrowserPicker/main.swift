import AppKit

// `BrowserPicker --check` validates the config from the terminal and exits.
if CommandLine.arguments.contains("--check") {
    exit(checkFromCommandLine())
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}

/// One-line summary of `show_menu` / `default_browser`, for --check and Check Config.
func menuBehavior(_ config: Config, _ res: Resolution) -> String {
    let trigger = config.settings.showMenu
    guard trigger != .always else { return "shown for every link" }
    let symbol = ["command": "⌘", "option": "⌥", "shift": "⇧", "control": "⌃"][trigger.rawValue] ?? ""
    return "shown when \(symbol) \(trigger.rawValue) is held while clicking; other links → \(res.defaultBrowser?.title ?? "none")"
}

func checkFromCommandLine() -> Int32 {
    do {
        try ConfigStore.ensureExists()
        let (config, lint) = try ConfigStore.load()
        let res = Resolver.resolve(config)
        print("Config: \(ConfigStore.fileURL.path)")
        print("Menu:   \(menuBehavior(config, res))\n")
        let width = res.browsers.map(\.title.count).max() ?? 0
        for b in res.browsers {
            let key = b.key.map { "[\($0)]" } ?? "   "
            let title = b.title.padding(toLength: width, withPad: " ", startingAt: 0)
            let args = b.arguments.isEmpty ? "" : "  " + b.arguments.joined(separator: " ")
            print("  \(key) \(title)  \(b.appURL.path)\(args)")
        }
        if res.browsers.isEmpty { print("  (no browsers)") }
        let warnings = lint + res.warnings
        if !warnings.isEmpty {
            print("\nWarnings:")
            warnings.forEach { print("  - \($0)") }
        }
        return 0
    } catch {
        FileHandle.standardError.write(Data("Config error: \(error.localizedDescription)\n".utf8))
        return 1
    }
}
