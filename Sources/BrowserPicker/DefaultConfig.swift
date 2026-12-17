import AppKit

/// Builds the starter config.yaml from the browsers (and Chrome profiles) installed on this Mac.
enum DefaultConfig {
    private static let knownBrowsers: [(id: String, name: String)] = [
        ("com.apple.Safari", "Safari"),
        ("org.mozilla.firefox", "Firefox"),
        ("com.google.Chrome", "Chrome"),
        ("com.brave.Browser", "Brave"),
        ("com.microsoft.edgemac", "Edge"),
        ("com.vivaldi.Vivaldi", "Vivaldi"),
        ("org.chromium.Chromium", "Chromium"),
        ("company.thebrowser.Browser", "Arc"),
        ("app.zen-browser.zen", "Zen"),
        ("com.kagi.kagimacOS", "Orion"),
    ]

    static func generate() -> String {
        var entries: [String] = []
        for browser in knownBrowsers
        where NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser.id) != nil {
            let profiles = Chromium.supportsProfiles(browser.id) ? Chromium.profiles(for: browser.id) : []
            if profiles.count > 1 {
                let names = profiles.map(\.name)
                for p in profiles {
                    // Refer to profiles by name (readable); fall back to the folder if two share a name.
                    let unique = names.filter { $0.caseInsensitiveCompare(p.name) == .orderedSame }.count == 1
                    entries.append(entry(
                        name: "\(browser.name) · \(p.name)", app: browser.id,
                        profile: unique ? p.name : p.directory,
                        comment: unique ? "folder: \(p.directory)" : nil))
                }
            } else {
                entries.append(entry(name: browser.name, app: browser.id, profile: nil, comment: nil))
            }
        }
        if entries.isEmpty {
            entries.append(entry(name: "Safari", app: "com.apple.Safari", profile: nil, comment: nil))
        }
        return header + entries.joined(separator: "\n") + footer
    }

    private static func entry(name: String, app: String, profile: String?, comment: String?) -> String {
        var s = "  - name: \(quote(name))\n    app: \(app)\n"
        if let profile {
            s += "    profile: \(quote(profile))"
            if let comment { s += "    # \(comment)" }
            s += "\n"
        }
        return s
    }

    private static func quote(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private static let header = """
    # Browser Picker
    # Each entry under `browsers` is one row in the picker menu, in this order.
    # Changes apply to the next link you open; no restart needed.
    #
    #   name:     label in the menu (default: the app name)
    #   app:      bundle id (com.google.Chrome), app name (Firefox) or path (~/Applications/Foo.app)
    #   profile:  Chromium browsers only (Chrome, Brave, Edge, Vivaldi):
    #             the profile name shown in the browser ("Work") or its folder ("Profile 1").
    #             "*" adds one row per profile.
    #   key:      key that picks the row while the menu is open (default: 1-9 in order)
    #   args:     extra command-line arguments; "{url}" is replaced by the link
    #
    # Check this file: menu bar globe icon → Check Config

    settings:
      # When a clicked link shows the menu:
      #   always                               every link
      #   command / option / shift / control   only while that key is held (e.g. ⌘-click);
      #                                        other links open in default_browser
      show_menu: always
      # default_browser: com.google.Chrome  # a row name ("Chrome · Work") or an app; default: first row
      show_url: true        # show the link at the top of the menu
      menu_bar_icon: true   # globe in the menu bar; when hidden, open the app again to get its menu

    browsers:

    """

    private static let footer = """

      # More examples:
      #
      # - name: Firefox (private)
      #   app: org.mozilla.firefox
      #   args: ["--private-window", "{url}"]
      #   key: p
      #
      # - name: Chrome
      #   app: com.google.Chrome
      #   profile: "*"          # one row per Chrome profile

    """
}
