import AppKit

/// One row in the picker, after the config has been checked against the installed apps.
struct ResolvedBrowser {
    let title: String
    let appURL: URL
    let bundleID: String?
    /// Command-line arguments; may contain "{url}". Empty means "just open the link with the app".
    let arguments: [String]
    var key: String?
    /// Profile picture to use as the menu icon instead of the app icon.
    let picture: URL?
}

struct Resolution {
    var browsers: [ResolvedBrowser] = []
    var warnings: [String] = []
    /// Where links go when the menu is not shown (see `show_menu`).
    var defaultBrowser: ResolvedBrowser?
}

enum Resolver {
    static func resolve(_ config: Config) -> Resolution {
        var out = Resolution()

        for (i, entry) in config.browsers.enumerated() {
            let label = "browsers[\(i)]"
            guard let appURL = findApp(entry.app) else {
                out.warnings.append("\(label): app '\(entry.app)' not found, skipped")
                continue
            }
            let bundleID = Bundle(url: appURL)?.bundleIdentifier
            if let id = bundleID, id == Bundle.main.bundleIdentifier {
                out.warnings.append("\(label): '\(entry.app)' is Browser Picker itself, skipped")
                continue
            }

            let appName = appURL.deletingPathExtension().lastPathComponent
            let extra = entry.args ?? []
            var key = entry.key?.trimmingCharacters(in: .whitespaces).lowercased()
            if let k = key, k.count != 1 {
                out.warnings.append("\(label): key '\(k)' must be a single character, ignored")
                key = nil
            }

            guard let profile = entry.profile?.trimmingCharacters(in: .whitespaces), !profile.isEmpty else {
                out.browsers.append(ResolvedBrowser(
                    title: entry.name ?? appName, appURL: appURL, bundleID: bundleID,
                    arguments: extra, key: key, picture: nil))
                continue
            }

            guard let id = bundleID, Chromium.supportsProfiles(id) else {
                out.warnings.append("\(label): '\(appName)' has no `profile` support (Chromium browsers only); use `args` instead. Profile ignored")
                out.browsers.append(ResolvedBrowser(
                    title: entry.name ?? appName, appURL: appURL, bundleID: bundleID,
                    arguments: extra, key: key, picture: nil))
                continue
            }

            let known = Chromium.profiles(for: id)

            if profile == "*" {
                if known.isEmpty { out.warnings.append("\(label): no \(appName) profiles found") }
                if key != nil { out.warnings.append("\(label): `key` is ignored with profile \"*\"") }
                for p in known {
                    out.browsers.append(ResolvedBrowser(
                        title: "\(entry.name ?? appName) · \(p.name)", appURL: appURL, bundleID: bundleID,
                        arguments: ["--profile-directory=\(p.directory)"] + extra, key: nil, picture: p.picture))
                }
                continue
            }

            let match = Chromium.find(profile, in: known)
            if match == nil {
                let names = known.map { "\($0.name) (\($0.directory))" }.joined(separator: ", ")
                out.warnings.append("\(label): no \(appName) profile '\(profile)'; using it as a folder name. Known: \(names.isEmpty ? "none" : names)")
            }
            out.browsers.append(ResolvedBrowser(
                title: entry.name ?? "\(appName) · \(match?.name ?? profile)", appURL: appURL, bundleID: bundleID,
                arguments: ["--profile-directory=\(match?.directory ?? profile)"] + extra,
                key: key, picture: match?.picture))
        }

        assignKeys(&out)
        out.defaultBrowser = resolveDefault(config.settings.defaultBrowser, in: &out)
        return out
    }

    /// `default_browser` is a row name ("Chrome · Work") or an app (com.google.Chrome);
    /// unset means the first row.
    private static func resolveDefault(_ spec: String?, in res: inout Resolution) -> ResolvedBrowser? {
        guard let spec else { return res.browsers.first }
        if let row = res.browsers.first(where: { $0.title.caseInsensitiveCompare(spec) == .orderedSame }) {
            return row
        }
        if let appURL = findApp(spec), Bundle(url: appURL)?.bundleIdentifier != Bundle.main.bundleIdentifier {
            return ResolvedBrowser(
                title: appURL.deletingPathExtension().lastPathComponent, appURL: appURL,
                bundleID: Bundle(url: appURL)?.bundleIdentifier, arguments: [], key: nil, picture: nil)
        }
        let fallback = res.browsers.first?.title ?? "none"
        res.warnings.append("default_browser '\(spec)' matches no row or app; using '\(fallback)'")
        return res.browsers.first
    }

    /// Entries without an explicit `key` get 1–9 in order, skipping keys already taken.
    private static func assignKeys(_ res: inout Resolution) {
        var used = Set<String>()
        for i in res.browsers.indices {
            guard let k = res.browsers[i].key else { continue }
            if used.contains(k) {
                res.warnings.append("key '\(k)' is used more than once; only the first entry keeps it")
                res.browsers[i].key = nil
            } else {
                used.insert(k)
            }
        }
        var free = (1...9).map(String.init).filter { !used.contains($0) }.makeIterator()
        for i in res.browsers.indices where res.browsers[i].key == nil {
            res.browsers[i].key = free.next()
        }
    }

    /// Accepts a bundle id (com.google.Chrome), an app name (Firefox) or a path (~/Applications/Foo.app).
    static func findApp(_ spec: String) -> URL? {
        let fm = FileManager.default
        let s = spec.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return nil }

        if s.contains("/") {
            let path = (s as NSString).expandingTildeInPath
            return fm.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil
        }
        if s.contains("."), !s.lowercased().hasSuffix(".app"),
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: s) {
            return url
        }
        let file = s.lowercased().hasSuffix(".app") ? s : s + ".app"
        let dirs = [
            "/Applications", "~/Applications", "/System/Applications", "/Applications/Setapp",
            "/System/Volumes/Preboot/Cryptexes/App/System/Applications",
        ]
        for dir in dirs {
            let path = ((dir as NSString).expandingTildeInPath as NSString).appendingPathComponent(file)
            if fm.fileExists(atPath: path) { return URL(fileURLWithPath: path) }
        }
        return nil
    }
}

enum Launcher {
    /// BROWSER_PICKER_DRY_RUN=1 logs what would be launched instead of launching it.
    static let dryRun = ProcessInfo.processInfo.environment["BROWSER_PICKER_DRY_RUN"] == "1"

    static func open(_ urls: [URL], with browser: ResolvedBrowser) {
        let args = expand(browser.arguments, urls: urls)
        let appPath = browser.appURL.path

        if dryRun {
            let what = args.isEmpty ? urls.map(\.absoluteString) : args
            log("dry-run: \(browser.title) → \(appPath) \(what.joined(separator: " "))")
            return
        }

        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true

        if args.isEmpty {
            NSWorkspace.shared.open(urls, withApplicationAt: browser.appURL, configuration: cfg) { _, error in
                if let error { log("failed to open with \(appPath): \(error.localizedDescription)") }
            }
        } else {
            // Same as `open -na App --args …`: a running Chromium browser receives the
            // arguments from the new process and opens the link in the right profile.
            cfg.arguments = args
            cfg.createsNewApplicationInstance = true
            NSWorkspace.shared.openApplication(at: browser.appURL, configuration: cfg) { _, error in
                if let error { log("failed to launch \(appPath): \(error.localizedDescription)") }
            }
        }
    }

    /// Replaces "{url}" with the link(s); appends the links if there is no placeholder.
    static func expand(_ template: [String], urls: [URL]) -> [String] {
        guard !template.isEmpty else { return [] }
        let links = urls.map(\.absoluteString)
        var out: [String] = []
        var placed = false
        for arg in template {
            if arg == "{url}" {
                out += links
                placed = true
            } else if arg.contains("{url}") {
                out.append(arg.replacingOccurrences(of: "{url}", with: links.first ?? ""))
                placed = true
            } else {
                out.append(arg)
            }
        }
        if !placed { out += links }
        return out
    }
}

enum URLParsing {
    private static let webSchemes: Set<String> = ["http", "https"]

    /// Strict: only explicit http(s) links (used for command-line arguments).
    static func webURL(_ string: String) -> URL? {
        guard let url = URL(string: string.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(), webSchemes.contains(scheme), url.host != nil
        else { return nil }
        return url
    }

    /// Lenient: finds links in a selection or the clipboard, including bare "example.com/path".
    static func urls(from pasteboard: NSPasteboard) -> [URL] {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] {
            let web = urls.filter { webSchemes.contains($0.scheme?.lowercased() ?? "") }
            if !web.isEmpty { return web }
        }
        guard let text = pasteboard.string(forType: .string) else { return [] }
        return urls(in: text)
    }

    static func urls(in text: String) -> [URL] {
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let found = detector
                .matches(in: text, range: NSRange(text.startIndex..., in: text))
                .compactMap(\.url)
                .filter { webSchemes.contains($0.scheme?.lowercased() ?? "") }
            if !found.isEmpty { return found }
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = webURL(trimmed) { return [url] }
        if !trimmed.contains(where: \.isWhitespace), trimmed.contains("."),
           let url = URL(string: "https://" + trimmed), url.host?.contains(".") == true {
            return [url]
        }
        return []
    }
}
