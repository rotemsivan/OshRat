import Foundation

/// Where the widget's digest lives: files in the **App Group** container,
/// the one place both the app and the widget extension can reach. The
/// group is per app variant, so the dev and release widgets each read their
/// own app's digest (`APP_GROUP` → `OshRatAppGroup`).
///
/// It holds two kinds of file under `Widget/`:
/// - `snapshot.json`, the `WidgetSnapshot`;
/// - `rat-<mood>.png`, one picture of the user's rat per mood the snapshot
///   uses. The app draws these with `ImageRenderer`, because the wardrobe
///   art and the rig live in the app's asset catalog and code, not the
///   extension's.
///
/// Only the app writes and only the widget reads, so the two can't race
/// the way the payment queue's two writers could (`PaymentInbox`). Each write
/// is atomic. A widget that reads mid-update sees the old file or the new
/// one, never half of either.
///
/// Compiled into the app and the widget extension.
nonisolated enum WidgetSnapshotStore {
    /// The widget's `kind`. It's the original quick-add widget's kind, kept so
    /// that widgets people already placed upgrade in place rather than vanish.
    static let widgetKind = "NewTransactionWidget"

    private static let snapshotFile = "snapshot.json"

    /// This variant's App Group, from Info.plist.
    static let groupID: String? = {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "OshRatAppGroup") as? String,
              id.hasPrefix("group.")
        else { return nil }
        return id
    }()

    /// `<group container>/Widget`, created on first use. `nil` without the
    /// entitlement, in which case there's nothing to share and the widget
    /// shows its not-set-up face.
    static var directory: URL? {
        guard let groupID,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
        else { return nil }
        let directory = container.appending(path: "Widget", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    // MARK: Reading

    /// The latest digest, or `nil` if the app hasn't written one yet (a fresh
    /// install, or an update from a build before this widget).
    static func load() -> WidgetSnapshot? {
        guard let url = directory?.appending(path: snapshotFile),
              let data = try? Data(contentsOf: url)
        else { return nil }
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }

    /// The rat picture for `mood` (`MascotMood.rawValue`).
    static func ratImageURL(mood: String) -> URL? {
        directory?.appending(path: "rat-\(mood).png")
    }

    // MARK: Writing (app only)

    static func save(_ snapshot: WidgetSnapshot) throws {
        guard let url = directory?.appending(path: snapshotFile) else { return }
        try encoder.encode(snapshot).write(to: url, options: .atomic)
    }

    static func saveRatImage(_ png: Data, mood: String) throws {
        guard let url = ratImageURL(mood: mood) else { return }
        try png.write(to: url, options: .atomic)
    }

    // MARK: Coding

    /// Dates as seconds since 1970, so they survive the trip exactly. The
    /// change check compares snapshots for equality, and ISO 8601 would round
    /// off the fractions.
    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }()
}
