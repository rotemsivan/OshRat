import Foundation

/// Where waiting Apple Pay payments live on disk — in the **App Group**, the
/// one place both processes that handle them can reach.
///
/// `LogPaymentIntent` is compiled into the app *and* the App Intents
/// extension (`OshRatIntents`). The system runs it in the app when the app
/// is already running, and in the small extension process when it isn't —
/// the usual case at the till. Whichever process runs it writes here, and
/// the app reads here (`IncomingPaymentRouter`).
///
/// **One file per payment** (`Payments/<id>.json`), not one list. The queue
/// used to be a single JSON array in the group's `UserDefaults`, and every
/// change was read, change, write back. Two writers at once lost one write:
/// the Wallet automation can run twice for one tap (once with the details,
/// once without), the two runs overlap, and whichever saved last erased the
/// other. That showed up as a payment whose notification arrived but whose
/// sheet never did, and as the stray empty payment that took its place.
/// `UserDefaults` also caches per process, so an app reading a stale copy
/// and writing it back could erase what the extension had just saved. With
/// a file each, adding a payment never touches another one, and `update`
/// only rewrites or deletes the payments it changed.
///
/// Each write rings a Darwin notification (`changed`), which the app listens
/// for, so a payment the extension saves while the app is open shows up at
/// once.
///
/// The group is per app variant, like everything else per-app
/// (`APP_GROUP` → `OshRatAppGroup`: `group.com.oshrat.app` /
/// `group.com.oshrat.app.dev`).
enum PaymentInbox {
    /// The old `UserDefaults` keys, read once by `migrateFromAppDefaultsIfNeeded`.
    private static let legacyQueueKey = "pendingPayments"
    private static let legacyLastReceivedKey = "lastReceivedPayment"

    private static let lastReceivedFile = "last-received.json"
    private static let lastDetailedFile = "last-detailed.json"

    /// How long after a payment that brought details an empty one counts as
    /// "the setup works, this tap just had nothing to say" (`deliver`).
    static let emptyAfterDetailedWindow: TimeInterval = 30 * 24 * 60 * 60

    /// How soon after a detailed delivery an empty one is taken as the same
    /// tap firing twice. Inside it, the empty one doesn't replace the
    /// detailed one as `lastReceived`, so the setup check doesn't flip to
    /// "nothing arrived" over a duplicate.
    static let duplicateWindow: TimeInterval = 10 * 60

    /// This variant's App Group, from Info.plist. `nil` only if the key is
    /// missing.
    static let groupID: String? = {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "OshRatAppGroup") as? String,
              id.hasPrefix("group.")
        else { return nil }
        return id
    }()

    private static var groupContainer: URL? {
        guard let groupID else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
    }

    /// Whether this process can really reach the shared container. Without
    /// the entitlement there's no container, and a payment saved here would
    /// be private to the process that saved it.
    static var isShared: Bool { groupContainer != nil }

    /// The folder that holds everything: in the group, or in this process's
    /// own Application Support when there's no group (the app then works
    /// alone, as it did before the extension).
    private static var directory: URL? {
        let base = groupContainer
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        guard let folder = base?.appending(path: "Payments", directoryHint: .isDirectory) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// The group's `UserDefaults`, only for moving the old queue out.
    private static var legacyGroupDefaults: UserDefaults? {
        guard isShared, let groupID else { return nil }
        return UserDefaults(suiteName: groupID)
    }

    /// The Darwin notification every write posts. Darwin names are global
    /// across apps, so it carries the group: the dev and release apps
    /// installed side by side mustn't ping each other.
    static var changed: String { "\(groupID ?? "oshrat").payments-changed" }

    // MARK: Reading

    /// Waiting payments, oldest first. A file that can't be read is skipped
    /// rather than taking the rest down with it.
    static func load() -> [PaymentPrefill] {
        guard let directory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return [] }
        return files
            .filter { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) != nil }
            .compactMap { read(PaymentPrefill.self, at: $0) }
            .sorted { ($0.receivedAt, $0.id.uuidString) < ($1.receivedAt, $1.id.uuidString) }
    }

    /// The newest payment delivered, kept after it leaves the queue — the
    /// setup screen's live check.
    static func lastReceived() -> PaymentPrefill? {
        directory.flatMap { read(PaymentPrefill.self, at: $0.appending(path: lastReceivedFile)) }
    }

    /// The newest delivery that brought any detail at all.
    static func lastDetailed() -> PaymentPrefill? {
        directory.flatMap { read(PaymentPrefill.self, at: $0.appending(path: lastDetailedFile)) }
    }

    // MARK: Writing

    /// What `deliver` did with a payment.
    enum Delivery: Equatable {
        /// Queued: it comes up for logging and deserves a notification.
        /// `replaced` are empty payments from the same tap that arrived just
        /// before it and were removed, whose notifications should go too.
        case queued(replaced: [UUID])
        /// Recorded for the setup check only (see `deliver`).
        case ignoredEmpty
    }

    /// A payment the automation just delivered.
    ///
    /// **An empty one is dropped once the setup is known to work** — when a
    /// payment with details arrived in the last `emptyAfterDetailedWindow`.
    /// The automation then demonstrably reads the payment, so a delivery
    /// with nothing in it is the automation running twice for one tap, or a
    /// tap that has no payment details (a transit gate, a pass). Queued, it
    /// was a blank sheet to dismiss. It's still recorded as the last
    /// delivery (outside the duplicate window), so if the setup really does
    /// break, the setup check and Settings say so.
    ///
    /// Before the first detailed payment, an empty one *is* queued: it's how
    /// a setup slip is noticed, and its notification says to check it.
    @discardableResult
    static func deliver(_ payment: PaymentPrefill) -> Delivery {
        if payment.receivedAnything {
            write(payment, to: lastDetailedFile)
            write(payment, to: lastReceivedFile)
            // The same tap's empty run, if it got here first.
            var replaced: [UUID] = []
            update { queue in
                let duplicates = queue.filter {
                    !$0.receivedAnything && !$0.isSkipped
                        && abs($0.receivedAt.timeIntervalSince(payment.receivedAt)) <= duplicateWindow
                }
                replaced = duplicates.map(\.id)
                queue.removeAll { replaced.contains($0.id) }
            }
            append(payment)
            return .queued(replaced: replaced)
        }
        let lastDetailed = lastDetailed()
        let sinceDetailed = lastDetailed.map { payment.receivedAt.timeIntervalSince($0.receivedAt) }
        if let sinceDetailed, sinceDetailed < emptyAfterDetailedWindow {
            if abs(sinceDetailed) > duplicateWindow {
                write(payment, to: lastReceivedFile)
                notifyChanged()
            }
            return .ignoredEmpty
        }
        write(payment, to: lastReceivedFile)
        append(payment)
        return .queued(replaced: [])
    }

    /// Adds a payment to the queue as a file of its own, touching no other.
    private static func append(_ payment: PaymentPrefill) {
        guard let directory else { return }
        write(payment, at: fileURL(for: payment.id, in: directory))
        notifyChanged()
    }

    /// Changes the queue and returns what it holds afterwards — the one way
    /// to change waiting payments. Only the payments the change touched are
    /// written or deleted, so one another process added meanwhile survives.
    @discardableResult
    static func update(_ change: (inout [PaymentPrefill]) -> Void) -> [PaymentPrefill] {
        guard let directory else { return [] }
        let before = load()
        var after = before
        change(&after)

        let beforeByID = Dictionary(before.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let keptIDs = Set(after.map(\.id))
        var changed = false
        for payment in after where beforeByID[payment.id] != payment {
            write(payment, at: fileURL(for: payment.id, in: directory))
            changed = true
        }
        for payment in before where !keptIDs.contains(payment.id) {
            try? FileManager.default.removeItem(at: fileURL(for: payment.id, in: directory))
            changed = true
        }
        if changed { notifyChanged() }
        return changed ? load() : before
    }

    /// Forgets the last deliveries, as a fresh install has none. For the
    /// tests, which run inside the dev app and share its folder.
    static func forgetDeliveries() {
        guard let directory else { return }
        for name in [lastReceivedFile, lastDetailedFile] {
            try? FileManager.default.removeItem(at: directory.appending(path: name))
        }
    }

    // MARK: Files

    private static func fileURL(for id: UUID, in directory: URL) -> URL {
        directory.appending(path: "\(id.uuidString).json")
    }

    private static func write(_ payment: PaymentPrefill, to name: String) {
        guard let directory else { return }
        write(payment, at: directory.appending(path: name))
    }

    /// Atomic, so the other process never reads half a file.
    private static func write(_ payment: PaymentPrefill, at url: URL) {
        guard let data = try? JSONEncoder().encode(payment) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private static func read<T: Decodable>(_ type: T.Type, at url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func notifyChanged() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(changed as CFString), nil, nil, true
        )
    }

    // MARK: Moving in

    /// Brings payments saved by earlier builds into the files, once: the
    /// queue that lived in the group's `UserDefaults` (1.1.1–1.2.1) and the
    /// one in the app's own defaults before the App Group existed. Merged by
    /// id, so a payment already on disk isn't doubled.
    static func migrateFromAppDefaultsIfNeeded() {
        guard let directory else { return }
        for defaults in [legacyGroupDefaults, UserDefaults.standard].compactMap({ $0 }) {
            if let data = defaults.data(forKey: legacyQueueKey),
               let stranded = try? JSONDecoder().decode([PaymentPrefill].self, from: data) {
                let known = Set(load().map(\.id))
                for payment in stranded where !known.contains(payment.id) {
                    write(payment, at: fileURL(for: payment.id, in: directory))
                }
                defaults.removeObject(forKey: legacyQueueKey)
            }
            if let data = defaults.data(forKey: legacyLastReceivedKey) {
                if lastReceived() == nil,
                   let last = try? JSONDecoder().decode(PaymentPrefill.self, from: data) {
                    write(last, to: lastReceivedFile)
                    if last.receivedAnything, lastDetailed() == nil { write(last, to: lastDetailedFile) }
                }
                defaults.removeObject(forKey: legacyLastReceivedKey)
            }
        }
    }
}
