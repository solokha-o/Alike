import Foundation

/// Switches for tab 1 work that ships in the binary before it goes live.
///
/// Read only here. No initializer takes the value, so no caller can turn a switch on
/// in a release build.
enum ScannerFeatureFlags {
    /// The "Next step" card under the home hero (Notion card «Поради про галерею та
    /// очищення на першій табі», concept B).
    ///
    /// Off in every release build until the release after 16.01.2027. In a debug build,
    /// launch with `-ShowTab1NextStep` to see it. `tools/check_release_binary_flags.py`
    /// fails `release-check` when the literal is in a Release app.
    static let showsNextStepCard: Bool = {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-ShowTab1NextStep")
        #else
        return false
        #endif
    }()
}
