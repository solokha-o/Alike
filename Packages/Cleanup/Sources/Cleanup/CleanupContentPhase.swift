import CleanupWorkspace

/// Which screen `CleanupView` shows, without the content. The fade runs when the
/// screen changes, not on every content update.
enum CleanupContentPhase: Equatable {
    case notLoaded
    case neverScanned
    case unavailable
    case content

    init(_ state: CleanupContentState) {
        switch state {
        case .notLoaded: self = .notLoaded
        case .neverScanned: self = .neverScanned
        case .unavailable: self = .unavailable
        case .content: self = .content
        }
    }
}
