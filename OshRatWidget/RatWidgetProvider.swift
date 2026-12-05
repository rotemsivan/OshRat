import WidgetKit

/// Reads the app's digest and lays out one entry per moment it describes:
/// now, each later hour the rat's mood changes (17:00, 19:00, midnight, and
/// tomorrow's), and the moment the digest goes stale.
///
/// The policy is `.never`. Nothing new can be learned without the app, and
/// the app reloads the timeline itself whenever it writes a new digest
/// (`WidgetSnapshotService`).
///
/// Methods are `nonisolated` because WidgetKit calls them off the main actor
/// and the target defaults types to `@MainActor`.
struct RatWidgetProvider: TimelineProvider {
    nonisolated func placeholder(in context: Context) -> RatWidgetEntry {
        .sample
    }

    nonisolated func getSnapshot(in context: Context, completion: @escaping (RatWidgetEntry) -> Void) {
        // The widget gallery: show a lived-in widget rather than an
        // invitation to set up, if the app hasn't written anything real yet.
        let snapshot = WidgetSnapshotStore.load()
        if context.isPreview, snapshot?.hasProfile != true {
            completion(.sample)
        } else {
            completion(RatWidgetEntry(date: .now, snapshot: snapshot ?? .notSetUp))
        }
    }

    nonisolated func getTimeline(in context: Context, completion: @escaping (Timeline<RatWidgetEntry>) -> Void) {
        let snapshot = WidgetSnapshotStore.load() ?? .notSetUp
        let now = Date.now
        let entries = ([now] + snapshot.refreshDates(after: now)).map {
            RatWidgetEntry(date: $0, snapshot: snapshot)
        }
        completion(Timeline(entries: entries, policy: .never))
    }
}
