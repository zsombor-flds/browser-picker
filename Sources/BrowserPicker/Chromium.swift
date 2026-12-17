import Foundation

struct ChromiumProfile {
    /// Folder inside the browser's user data dir: "Default", "Profile 3", …
    let directory: String
    /// Name shown in the browser's profile switcher.
    let name: String
    /// Google account picture, if the profile is signed in.
    let picture: URL?
}

/// Profile discovery for Chromium-based browsers. Profiles are read from the
/// browser's "Local State" file and opened with --profile-directory.
enum Chromium {
    /// Bundle id → user data dir, relative to ~/Library/Application Support.
    static let userDataDirs: [String: String] = [
        "com.google.chrome": "Google/Chrome",
        "com.google.chrome.beta": "Google/Chrome Beta",
        "com.google.chrome.dev": "Google/Chrome Dev",
        "com.google.chrome.canary": "Google/Chrome Canary",
        "org.chromium.chromium": "Chromium",
        "com.brave.browser": "BraveSoftware/Brave-Browser",
        "com.microsoft.edgemac": "Microsoft Edge",
        "com.vivaldi.vivaldi": "Vivaldi",
    ]

    static func supportsProfiles(_ bundleID: String?) -> Bool {
        guard let id = bundleID else { return false }
        return userDataDirs[id.lowercased()] != nil
    }

    static func userDataDir(_ bundleID: String) -> URL? {
        guard let rel = userDataDirs[bundleID.lowercased()] else { return nil }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support")
            .appendingPathComponent(rel)
    }

    static func profiles(for bundleID: String) -> [ChromiumProfile] {
        guard let dir = userDataDir(bundleID),
              let data = try? Data(contentsOf: dir.appendingPathComponent("Local State")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profile = json["profile"] as? [String: Any],
              let cache = profile["info_cache"] as? [String: Any]
        else { return [] }

        let order = profile["profiles_order"] as? [String] ?? []
        let keys = cache.keys.sorted { a, b in
            let ia = order.firstIndex(of: a) ?? .max
            let ib = order.firstIndex(of: b) ?? .max
            if ia != ib { return ia < ib }
            return a.localizedStandardCompare(b) == .orderedAscending
        }

        return keys.map { key in
            let info = cache[key] as? [String: Any] ?? [:]
            let name = (info["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? key
            let pictureFile = (info["gaia_picture_file_name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? "Google Profile Picture.png"
            let picture = dir.appendingPathComponent(key).appendingPathComponent(pictureFile)
            return ChromiumProfile(
                directory: key,
                name: name,
                picture: FileManager.default.fileExists(atPath: picture.path) ? picture : nil
            )
        }
    }

    /// Matches a profile by folder ("Profile 3") or by display name ("Work"), case-insensitively.
    static func find(_ query: String, in profiles: [ChromiumProfile]) -> ChromiumProfile? {
        profiles.first { $0.directory == query }
            ?? profiles.first { $0.name.caseInsensitiveCompare(query) == .orderedSame }
            ?? profiles.first { $0.directory.caseInsensitiveCompare(query) == .orderedSame }
    }
}
