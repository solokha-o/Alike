//
//  TabManager.swift
//  Alike
//
//  Created by Oleksand S on 27.01.2026.
//

import Cleanup
import Core
import Scanner
import SwiftUI
import WidgetSupport

/// Manages tab navigation and state
@MainActor
@Observable
final class TabManager {
    // MARK: - Tab Definition

    enum Tab: String, CaseIterable, Hashable {
        case scanner
        case cleanup
        case settings

        var title: String {
            switch self {
            case .scanner: AlikeL10n.Tab.scanner
            case .cleanup: AlikeL10n.Tab.cleanup
            case .settings: AlikeL10n.Tab.settings
            }
        }

        var icon: String {
            switch self {
            case .scanner: "viewfinder"
            case .cleanup: "photo.stack"
            case .settings: "gear"
            }
        }

        var accessibilityID: String {
            switch self {
            case .scanner: AccessibilityID.TabBar.scanner
            case .cleanup: AccessibilityID.TabBar.cleanup
            case .settings: AccessibilityID.TabBar.settings
            }
        }
    }

    // MARK: - State

    var selectedTab: Tab = .scanner
    var shouldStartScan = false
    var needsRescan = false
    /// `true` while `ScannerView` shows its paywall or the guide. Written by the scanner
    /// through a binding, read by anything that wants the home screen to itself.
    var isScannerModalPresented = false
    /// Where inside cleanup something outside the app asked to land — the same shape of
    /// carried intent as `shouldStartScan`, which `ScannerView` already consumes as a
    /// binding. `CleanupView` clears it once it has acted on it.
    var pendingCleanupEntry: CleanupWidgetEntry?

    // MARK: - Actions

    func navigateToScanner(andStartScan: Bool = false) {
        selectedTab = .scanner
        if andStartScan {
            shouldStartScan = true
        }
    }

    /// `entry` defaults to `nil`, so the existing no-argument call sites are unchanged
    /// and still mean "just show the tab".
    func navigateToCleanup(entry: CleanupWidgetEntry? = nil) {
        selectedTab = .cleanup
        if let entry {
            pendingCleanupEntry = entry
        }
    }

    /// Where a widget tap lands. Every destination is the cleanup tab; the category ones
    /// also carry the entry `CleanupView` resolves (and gates) once its content loads.
    func follow(_ destination: WidgetDestination) {
        switch destination {
        case .cleanup:
            navigateToCleanup()
        case .resumeReview:
            navigateToCleanup(entry: .resumeReview)
        case .similarPhotos:
            navigateToCleanup(entry: .similarPhotos)
        case .screenshots:
            navigateToCleanup(entry: .category(.screenshots))
        case .blurredPhotos:
            navigateToCleanup(entry: .category(.blurredPhotos))
        }
    }

    func requestRescan() {
        needsRescan = true
    }

    func triggerRescan() {
        needsRescan = false
        navigateToScanner(andStartScan: true)
    }

    func dismissRescan() {
        needsRescan = false
    }
}

extension WidgetDestination {
    /// A "Next step" card on tab 1 opens the same place as the widget link of the same
    /// name, through the same `TabManager.follow(_:)`. A target that is gone resolves to
    /// the cleanup root in `CleanupWidgetEntry.resolution`, as it does for the widget.
    init(nextStep route: ScannerNextStepRoute) {
        switch route {
        case .resumeReview: self = .resumeReview
        case .similarPhotos: self = .similarPhotos
        case .screenshots: self = .screenshots
        case .blurredPhotos: self = .blurredPhotos
        }
    }
}
