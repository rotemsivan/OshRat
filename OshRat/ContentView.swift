//
//  ContentView.swift
//  OshRat
//
//  Created by Rotem Sivan on 04/06/2026.
//

import SwiftUI
import SwiftData
import CoreData

/// Top-level router for the app.
///
/// On the very first launch there is no `UserProfile` in SwiftData, so we
/// show the onboarding flow (welcome screen → setup wizard). Once the
/// wizard finishes and commits a profile, the `@Query` here re-runs,
/// `profiles` becomes non-empty, and we swap in the dashboard instead.
/// No persistent "did the user onboard?" flag needed — the data itself
/// is the source of truth.
///
/// A returning user starts on `LoginView`, the brand screen, and enters the
/// dashboard from there. That's per launch (plain `@State`), not remembered.
/// The login is skipped when the app was opened to *do* something — the
/// widget's quick add, or an Apple Pay payment to log — since stopping at a
/// front door on the way would only get in the way.
struct ContentView: View {
    @Query(sort: \UserProfile.createdAt) private var profiles: [UserProfile]
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    /// The pending "merge what sync just brought in" pass — see
    /// `scheduleDeduplication`.
    @State private var dedupeTask: Task<Void, Never>?

    @State private var hasEntered = Self.skipsLoginAtLaunch

    private let paymentRouter = IncomingPaymentRouter.shared
    private let linkRouter = DeepLinkRouter.shared

    var body: some View {
        Group {
            if profiles.isEmpty {
                OnboardingFlowView()
            } else if hasEntered {
                HomeView()
                    .transition(.opacity)
            } else {
                LoginView(onEnter: enter)
                    .transition(.opacity)
            }
        }
        // The one place URLs arrive. The widget's link is parked in the router
        // for `HomeView` and goes straight past the login. Before onboarding
        // there's no account to log against, so it's ignored.
        .onOpenURL(perform: handleURL)
        // The evening reminder's "רישום תנועה" parks the same request
        // without a URL, so it's picked up here and goes past the login too.
        .onChange(of: linkRouter.pending, initial: true) { _, pending in
            if pending != nil, !profiles.isEmpty { hasEntered = true }
        }
        // A card payment from the Wallet automation, likewise. `initial`
        // catches one that arrived on a cold launch, before this view existed.
        .onChange(of: paymentRouter.pending?.id, initial: true) { _, pendingID in
            enterForPayment(pendingID)
        }
        // Coming back from a payment notification: the payment was saved by
        // the action while the app sat in the background.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshPayments()
                SyncDeduplicator.run(in: modelContext, includingCategories: false)
            }
            // Leaving the app is when the Home Screen and its widget come
            // back into view, with whatever was just done counted. It only
            // writes and reloads when the digest changed.
            if phase == .background {
                WidgetSnapshotService.publish(in: modelContext)
            }
        }
        // iCloud sync imported another device's changes: fold together any
        // rows both devices created (`SyncDeduplicator`). Imports come in
        // bursts, so this waits for a quiet moment rather than running per
        // batch.
        .onReceive(NotificationCenter.default.publisher(for: .NSPersistentStoreRemoteChange)) { _ in
            scheduleDeduplication()
        }
        // Finishing the wizard (or a DEBUG demo deploy from the onboarding
        // screen) lands on the dashboard — the user is already in.
        .onChange(of: profiles.isEmpty) { wasEmpty, isEmpty in
            enterAfterOnboarding(wasEmpty: wasEmpty, isEmpty: isEmpty)
        }
        // Install the global "tap outside a text input to dismiss the
        // keyboard" gesture once the window is live. `OshRatApp.init`
        // runs before any window exists, so we defer this to the first
        // time the root view appears.
        .onAppear { KeyboardDismissTapInstaller.shared.install() }
    }

    private func enter() {
        withAnimation(.easeInOut(duration: 0.4)) {
            hasEntered = true
        }
    }

    private func scheduleDeduplication() {
        dedupeTask?.cancel()
        dedupeTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            SyncDeduplicator.run(in: modelContext, includingCategories: false)
        }
    }

    /// Picks up what the background action saved, and deletes (with their
    /// notifications) payments that waited past `PaymentPrefill.freshness`.
    private func refreshPayments() {
        paymentRouter.reload()
        paymentRouter.removeExpired().forEach { PaymentNotifier.clear($0) }
    }

    private func handleURL(_ url: URL) {
        guard let destination = DeepLink.destination(of: url), !profiles.isEmpty else { return }
        linkRouter.pending = destination
        hasEntered = true
    }

    private func enterForPayment(_ pendingID: UUID?) {
        guard pendingID != nil, !profiles.isEmpty else { return }
        hasEntered = true
    }

    private func enterAfterOnboarding(wasEmpty: Bool, isEmpty: Bool) {
        if wasEmpty && !isEmpty { hasEntered = true }
    }

    /// DEBUG: the screenshot hooks that open on a particular screen
    /// (`-demoTab`, `-demoWardrobe`) skip the login, as does `-skipLogin`.
    private static var skipsLoginAtLaunch: Bool {
        #if DEBUG
        ["-skipLogin", "-demoTab", "-demoWardrobe"].contains { LaunchArguments.contains($0) }
        #else
        false
        #endif
    }
}

#Preview {
    ContentView()
        .modelContainer(for: OshRatSchema.models, inMemory: true)
}
