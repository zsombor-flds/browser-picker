import Foundation
import Yams

struct Settings: Decodable {
    var showURL = true
    var menuBarIcon = true

    enum CodingKeys: String, CodingKey {
        case showURL = "show_url"
        case menuBarIcon = "menu_bar_icon"
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        showURL = try c.decodeIfPresent(Bool.self, forKey: .showURL) ?? true
        menuBarIcon = try c.decodeIfPresent(Bool.self, forKey: .menuBarIcon) ?? true
    }
}

struct BrowserEntry: Decodable {
    /// Label in the menu. Defaults to the app name (plus the profile name).
    var name: String?
    /// Bundle id, app name or path to the .app.
    var app: String
    /// Chromium profile: display name, profile folder, or "*" for all profiles.
    var profile: String?
    /// Extra command-line arguments. "{url}" is replaced by the link.
    var args: [String]?
    /// Key that picks this entry while the menu is open.
    var key: String?
}

struct Config: Decodable {
    var settings = Settings()
    var browsers: [BrowserEntry] = []

    enum CodingKeys: String, CodingKey { case settings, browsers }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        settings = try c.decodeIfPresent(Settings.self, forKey: .settings) ?? Settings()
        browsers = try c.decodeIfPresent([BrowserEntry].self, forKey: .browsers) ?? []
    }
}

struct ConfigError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum ConfigStore {
    /// ~/.config/browser-picker/config.yaml, or $BROWSER_PICKER_CONFIG.
    static var fileURL: URL {
        if let custom = ProcessInfo.processInfo.environment["BROWSER_PICKER_CONFIG"], !custom.isEmpty {
            return URL(fileURLWithPath: (custom as NSString).expandingTildeInPath)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/browser-picker/config.yaml")
    }

    /// Writes a starter config (with the browsers and Chrome profiles found on this Mac) if none exists.
    static func ensureExists() throws {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: fileURL.path) else { return }
        try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try DefaultConfig.generate().write(to: fileURL, atomically: true, encoding: .utf8)
        log("wrote starter config to \(fileURL.path)")
    }

    /// Parses the config. Returns warnings for keys that are not understood (typos).
    static func load() throws -> (Config, [String]) {
        let text: String
        do {
            text = try String(contentsOf: fileURL, encoding: .utf8)
        } catch {
            throw ConfigError(message: "cannot read \(fileURL.path): \(error.localizedDescription)")
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ConfigError(message: "config file is empty")
        }
        do {
            let config = try YAMLDecoder().decode(Config.self, from: text)
            return (config, lint(text))
        } catch {
            throw ConfigError(message: describe(error))
        }
    }

    private static let topKeys: Set<String> = ["settings", "browsers"]
    private static let settingKeys: Set<String> = ["show_url", "menu_bar_icon"]
    private static let entryKeys: Set<String> = ["name", "app", "profile", "args", "key"]

    private static func lint(_ text: String) -> [String] {
        guard let root = (try? Yams.load(yaml: text)) as? [String: Any] else { return [] }
        var warnings: [String] = []
        for key in root.keys.sorted() where !topKeys.contains(key) {
            warnings.append("unknown top-level key '\(key)'")
        }
        if let settings = root["settings"] as? [String: Any] {
            for key in settings.keys.sorted() where !settingKeys.contains(key) {
                warnings.append("settings: unknown key '\(key)'")
            }
        }
        if let browsers = root["browsers"] as? [Any] {
            for (i, item) in browsers.enumerated() {
                guard let entry = item as? [String: Any] else { continue }
                for key in entry.keys.sorted() where !entryKeys.contains(key) {
                    warnings.append("browsers[\(i)]: unknown key '\(key)'")
                }
            }
        }
        return warnings
    }

    private static func describe(_ error: Error) -> String {
        if let e = error as? DecodingError {
            switch e {
            case .keyNotFound(let key, let ctx):
                return "\(path(ctx.codingPath)): missing required key '\(key.stringValue)'"
            case .dataCorrupted(let ctx) where ctx.underlyingError is YamlError:
                return "YAML syntax error: \(ctx.underlyingError!)"
            case .typeMismatch(_, let ctx), .valueNotFound(_, let ctx), .dataCorrupted(let ctx):
                return "\(path(ctx.codingPath)): \(ctx.debugDescription)"
            @unknown default:
                return "\(e)"
            }
        }
        if let e = error as? YamlError { return "YAML syntax error: \(e)" }
        return error.localizedDescription
    }

    private static func path(_ codingPath: [CodingKey]) -> String {
        let p = codingPath.map { key in key.intValue.map { "[\($0)]" } ?? ".\(key.stringValue)" }.joined()
        return p.isEmpty ? "config" : String(p.drop(while: { $0 == "." }))
    }
}

func log(_ message: String) {
    FileHandle.standardError.write(Data("[browser-picker] \(message)\n".utf8))
}
