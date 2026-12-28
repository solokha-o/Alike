/// The accessibility identifiers that UI tests use to find elements.
///
/// A name has the form `package.screen.element`. VoiceOver does not read it. Elements
/// that repeat, for example cluster cards, share one identifier, and a test selects one
/// by position.
///
/// `AlikeUITests` compiles this same file, so it must not use any other code of `Core`.
/// The rules are in `Docs/testing/ui-tests.md`.
public enum AccessibilityID {
    public enum Welcome {
        public static let backButton = "welcome.onboarding.backButton"
        public static let nextButton = "welcome.onboarding.nextButton"
        /// The last page: it asks for photo access.
        public static let finishButton = "welcome.onboarding.finishButton"
        public static let openSettingsButton = "welcome.accessDenied.openSettingsButton"
    }

    public enum Scanner {
        public static let guideButton = "scanner.home.guideButton"
        public static let scanButton = "scanner.home.scanButton"
        public static let openCleanupButton = "scanner.home.openCleanupButton"
        /// There only while a scan that the user started runs.
        public static let scanProgress = "scanner.home.scanProgress"
        /// The button of the card that offers Pro after the first useful scan.
        public static let premiumOfferButton = "scanner.home.premiumOfferButton"
    }

    public enum Cleanup {
        public static let list = "cleanup.home.list"
        /// Every cluster card has this identifier.
        public static let clusterCard = "cleanup.home.clusterCard"
        public static let rescanButton = "cleanup.home.rescanButton"
        public static let screenshotsCategory = "cleanup.home.screenshotsCategory"
        public static let blurredPhotosCategory = "cleanup.home.blurredPhotosCategory"
        /// The title of the empty state after a scan that found nothing.
        public static let noOpportunitiesTitle = "cleanup.home.noOpportunitiesTitle"
        /// Before iOS 27 only: later the button is an item of the system overflow menu,
        /// and a menu item loses its identifier.
        public static let filterAndSortButton = "cleanup.home.filterAndSortButton"
        public static let sortPicker = "cleanup.filterAndSort.sortPicker"
        public static let unlockFiltersButton = "cleanup.filterAndSort.unlockFiltersButton"
        public static let resetButton = "cleanup.filterAndSort.resetButton"
        public static let doneButton = "cleanup.filterAndSort.doneButton"
    }

    /// The column menu of Cleanup (before iOS 27 only) and of the screenshot screen in Details.
    public enum PhotoGrid {
        public static let columnsMenu = "designSystem.photoGrid.columnsMenu"
    }

    public enum Details {
        /// Every photo tile has this identifier.
        /// The screenshot cleanup screen uses the same tile, so this does not prove which screen is open.
        public static let photoTile = "details.clusterReview.photoTile"
        public static let reviewedToggle = "details.clusterReview.reviewedToggle"
        public static let moreMenu = "details.clusterReview.moreMenu"
        public static let moveButton = "details.clusterReview.moveButton"
        public static let confirmMoveButton = "details.moveConfirmation.moveButton"
        public static let cancelMoveButton = "details.moveConfirmation.cancelButton"
        /// The fullscreen photo of the group review. The screenshot cleanup screen opens the same view.
        public static let pagerCloseButton = "details.photoPager.closeButton"
    }

    public enum Paywall {
        public static let yearlyPlan = "purchases.paywall.yearlyPlan"
        public static let monthlyPlan = "purchases.paywall.monthlyPlan"
        public static let lifetimePlan = "purchases.paywall.lifetimePlan"
        public static let purchaseButton = "purchases.paywall.purchaseButton"
        public static let restoreButton = "purchases.paywall.restoreButton"
        public static let closeButton = "purchases.paywall.closeButton"
        /// The title and the message of the paywall. They name the feature that opened it.
        public static let hero = "purchases.paywall.hero"
        /// There only while Pro is active.
        public static let activeTitle = "purchases.paywall.activeTitle"
        /// The message after a failed purchase or restore.
        public static let errorMessage = "purchases.paywall.errorMessage"
        /// Any other message, for example after a restore that found nothing.
        public static let noticeMessage = "purchases.paywall.noticeMessage"
        public static let renewalTerms = "purchases.paywall.renewalTerms"
        public static let trialTerms = "purchases.paywall.trialTerms"
        /// The card that offers Pro for more than one selected photo.
        public static let batchUpsellButton = "purchases.batchUpsell.viewProButton"
    }

    public enum Settings {
        public static let viewPlansButton = "settings.home.viewPlansButton"
        public static let restoreButton = "settings.home.restoreButton"
        public static let languageButton = "settings.home.languageButton"
        public static let sensitivityPicker = "settings.home.sensitivityPicker"
        public static let resetBestShotButton = "settings.home.resetBestShotButton"
        public static let reminderToggle = "settings.home.reminderToggle"
        public static let customizeReminderButton = "settings.home.customizeReminderButton"
        public static let guideButton = "settings.home.guideButton"
        public static let shareButton = "settings.home.shareButton"
        public static let rateButton = "settings.home.rateButton"
        public static let contactLink = "settings.home.contactLink"
        public static let deleteDataButton = "settings.home.deleteDataButton"
        public static let privacyPolicyLink = "settings.home.privacyPolicyLink"
        public static let termsOfUseLink = "settings.home.termsOfUseLink"
        public static let confirmDeleteDataButton = "settings.deleteData.deleteButton"
    }

    public enum UserGuide {
        /// Only the sheet has it. In Settings the guide is a pushed screen.
        public static let closeButton = "userGuide.sheet.closeButton"
    }

    public enum TabBar {
        public static let scanner = "app.tabBar.scanner"
        public static let cleanup = "app.tabBar.cleanup"
        public static let settings = "app.tabBar.settings"
    }
}
