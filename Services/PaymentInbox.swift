import Foundation
import os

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

    /// How close to a detailed delivery an empty one is marked as possibly
    /// the same tap firing twice (`PaymentPrefill.possibleDuplicate`). Inside
    /// it, the empty one doesn't replace the detailed one as `lastReceived`,
    /// so the setup check doesn't flip to "nothing arrived" over a duplicate.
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
        /// `parked` are empty payments that arrived just before it, now
        /// marked as possible duplicates and parked, whose notifications
        /// should go.
        case queued(parked: [UUID])
        /// An empty payment, kept but parked (see `deliver`): it waits in the
        /// transactions list's "N תשלומים ממתינים" without a notification.
        case parkedEmpty
        /// An empty payment right after a detailed one: parked too, marked as
        /// possibly the same tap's repeat run.
        case parkedDuplicate
    }

    /// A payment the automation just delivered. Throws if it couldn't be
    /// saved, so the intent can say so instead of posting a notification
    /// with nothing behind it.
    ///
    /// A payment **with details** (an amount or a merchant) is queued, and
    /// any empty one that got here just before it is marked and parked.
    ///
    /// An **empty** one, once the setup is known to work (a detailed payment
    /// arrived in the last `emptyAfterDetailedWindow`), is **parked**: queued
    /// as skipped, with no notification, to be filled in by hand from the
    /// transactions list. Wallet sometimes hands over a real payment with no
    /// amount and no merchant (Apple forums, thread 797233), so an empty one
    /// is never dropped. Within `duplicateWindow` of a detailed one it's
    /// probably that tap running twice, but two quick purchases look the
    /// same from here, so it's only marked (`possibleDuplicate`) and expires
    /// sooner.
    ///
    /// Before the first detailed payment, an empty one is queued with a
    /// notification: it's how a setup slip is noticed.
    @discardableResult
    static func deliver(_ payment: PaymentPrefill) throws -> Delivery {
        let delivery = try decide(payment)
        log(.delivered(payment, delivery))
        return delivery
    }

    private static func decide(_ payment: PaymentPrefill) throws -> Delivery {
        if payment.hasPaymentDetails {
            // The payment itself first: it's the one thing that must not be lost.
            try append(payment)
            try? write(payment, to: lastDetailedFile)
            try? write(payment, to: lastReceivedFile)
            // Maybe the same tap's empty run, if it got here first — unless
            // it's on screen right now.
            var parked: [UUID] = []
            update { queue in
                for index in queue.indices {
                    let other = queue[index]
                    guard other.id != payment.id, !other.hasPaymentDetails, !other.isClaimed,
                          other.possibleDuplicate != true,
                          abs(other.receivedAt.timeIntervalSince(payment.receivedAt)) <= duplicateWindow
                    else { continue }
                    queue[index].possibleDuplicate = true
                    queue[index].skippedAt = other.skippedAt ?? payment.receivedAt
                    parked.append(other.id)
                }
            }
            return .queued(parked: parked)
        }
        let sinceDetailed = lastDetailed().map { payment.receivedAt.timeIntervalSince($0.receivedAt) }
        if let sinceDetailed, sinceDetailed < emptyAfterDetailedWindow {
            var parked = payment
            parked.skippedAt = payment.receivedAt
            if abs(sinceDetailed) <= duplicateWindow {
                parked.possibleDuplicate = true
                try append(parked)
                return .parkedDuplicate
            }
            try append(parked)
            try? write(payment, to: lastReceivedFile)
            return .parkedEmpty
        }
        try append(payment)
        try? write(payment, to: lastReceivedFile)
        return .queued(parked: [])
    }

    /// Adds a payment to the queue as a file of its own, touching no other.
    private static func append(_ payment: PaymentPrefill) throws {
        guard let directory else { throw InboxError.noFolder }
        try write(payment, at: fileURL(for: payment.id, in: directory))
        notifyChanged()
    }

    enum InboxError: Error {
        case noFolder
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
            do {
                try write(payment, at: fileURL(for: payment.id, in: directory))
            } catch {
                log(.failure("update: \(error.localizedDescription)"))
            }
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
        for name in [lastReceivedFile, lastDetailedFile, deliveryLogFile] {
            try? FileManager.default.removeItem(at: directory.appending(path: name))
        }
    }

    // MARK: Files

    private static func fileURL(for id: UUID, in directory: URL) -> URL {
        directory.appending(path: "\(id.uuidString).json")
    }

    private static func write(_ payment: PaymentPrefill, to name: String) throws {
        guard let directory else { throw InboxError.noFolder }
        try write(payment, at: directory.appending(path: name))
    }

    /// Atomic, so the other process never reads half a file. Throws, so a
    /// payment that didn't reach the disk is never reported as saved.
    private static func write(_ payment: PaymentPrefill, at url: URL) throws {
        try JSONEncoder().encode(payment).write(to: url, options: .atomic)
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
                    try? write(payment, at: fileURL(for: payment.id, in: directory))
                }
                defaults.removeObject(forKey: legacyQueueKey)
            }
            if let data = defaults.data(forKey: legacyLastReceivedKey) {
                if lastReceived() == nil,
                   let last = try? JSONDecoder().decode(PaymentPrefill.self, from: data) {
                    try? write(last, to: lastReceivedFile)
                    if last.hasPaymentDetails, lastDetailed() == nil { try? write(last, to: lastDetailedFile) }
                }
                defaults.removeObject(forKey: legacyLastReceivedKey)
            }
        }
    }
}

// MARK: - Delivery log

/// A short on-disk history of what happened to each payment: which process
/// ran the action, which details arrived (as yes/no, never the values), and
/// what was decided, then what the app did with it. Payments that went
/// missing couldn't be traced, because nothing recorded the runs that
/// dropped them. The setup check card shows it ("יומן קבלה") and can share
/// it, and each line also goes to the system log (`os.Logger`, subsystem
/// `com.oshrat.payments`), so Console on a Mac shows it live.
///
/// Both processes append to it. Lines are small single writes to a file
/// opened for appending, so they don't interleave; a trim racing an append
/// can at worst lose a line, which a diagnostic log can afford.
extension PaymentInbox {
    fileprivate static let deliveryLogFile = "deliveries.jsonl"
    private static let logLimit = 400
    private static let logTrimTo = 200

    /// One line of the log.
    struct LogEntry: Codable, Identifiable, Equatable {
        var id = UUID()
        var date: Date
        /// "app" or "extension": where the action ran.
        var process: String
        /// What happened, in a few words ("queued", "parked-empty", "claimed").
        var event: String
        /// Which details arrived, for deliveries.
        var amount: Bool?
        var merchant: Bool?
        var card: Bool?
        /// The payment, to follow it from arrival to logging.
        var paymentID: UUID?
        var note: String?
    }

    enum LogEvent {
        /// iOS started the extension's process. It may do so for other
        /// reasons than a payment, so on its own this proves only a launch.
        case launched
        /// The action began, before it did anything else. One of these with
        /// no delivery after it is a run iOS cut off.
        case started(UUID)
        case delivered(PaymentPrefill, Delivery)
        case notification(PaymentPrefill, String)
        case app(String, PaymentPrefill)
        case failure(String)
    }

    static func log(_ event: LogEvent) {
        let process = (Bundle.main.bundleIdentifier ?? "").hasSuffix(".intents") ? "extension" : "app"
        var entry = LogEntry(date: .now, process: process, event: "")
        switch event {
        case .launched:
            entry.event = "launched"
        case let .started(paymentID):
            entry.event = "started"
            entry.paymentID = paymentID
        case let .delivered(payment, delivery):
            entry.amount = payment.arrived(.amount)
            entry.merchant = payment.arrived(.merchant)
            entry.card = payment.arrived(.card)
            entry.paymentID = payment.id
            switch delivery {
            case .queued(let parked):
                entry.event = "queued"
                if !parked.isEmpty { entry.note = "parked \(parked.count) empty" }
            case .parkedEmpty: entry.event = "parked-empty"
            case .parkedDuplicate: entry.event = "parked-duplicate"
            }
        case let .notification(payment, result):
            entry.event = "notification-\(result)"
            entry.paymentID = payment.id
        case let .app(what, payment):
            entry.event = what
            entry.paymentID = payment.id
        case let .failure(message):
            entry.event = "error"
            entry.note = message
        }
        logger.info("\(entry.process, privacy: .public) \(entry.event, privacy: .public) \(entry.paymentID?.uuidString ?? "-", privacy: .public) \(entry.note ?? "", privacy: .public)")
        appendLine(entry)
    }

    /// The log, newest first.
    static func deliveryLog() -> [LogEntry] {
        guard let url = directory?.appending(path: deliveryLogFile),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [] }
        let decoder = JSONDecoder()
        return text.split(separator: "\n")
            .compactMap { try? decoder.decode(LogEntry.self, from: Data($0.utf8)) }
            .reversed()
    }

    /// The raw log file, for the share button.
    static var deliveryLogURL: URL? {
        directory?.appending(path: deliveryLogFile)
    }

    private static let logger = Logger(subsystem: "com.oshrat.payments", category: "inbox")

    private static func appendLine(_ entry: LogEntry) {
        guard let url = directory?.appending(path: deliveryLogFile),
              var line = try? JSONEncoder().encode(entry)
        else { return }
        line.append(0x0A)
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            try? line.write(to: url, options: .atomic)
        }
        trimLogIfNeeded(at: url)
    }

    private static func trimLogIfNeeded(at url: URL) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let lines = text.split(separator: "\n")
        guard lines.count > logLimit else { return }
        let kept = lines.suffix(logTrimTo).joined(separator: "\n") + "\n"
        try? kept.write(to: url, atomically: true, encoding: .utf8)
    }
}
