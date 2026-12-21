import Testing

/// The parent of every UI test suite. A feature adds its suite in an extension:
///
///     extension UITests {
///         @MainActor struct CleanupTests { … }
///     }
///
/// `.serialized` has a reason: all UI tests drive the same app on the same device, so
/// two tests that overlap would launch and terminate each other's app. The trait
/// applies to nested suites too. `-parallel-testing-enabled NO` does not replace it,
/// because it only stops simulator clones.
@Suite(.serialized) enum UITests {}
