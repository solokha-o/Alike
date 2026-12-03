import SwiftUI

// MARK: - Zoom Transition

extension View {
    /// Marks this view as the place a zoom transition starts from and returns to.
    ///
    /// Pair it with `alikeZoomTransition(sourceID:in:)` on the pushed or presented
    /// view, with the same `id` and namespace. Before iOS 18, and on macOS, the view
    /// is unchanged and the standard push or cover runs.
    @ViewBuilder
    public func alikeZoomSource(id: some Hashable, in namespace: Namespace.ID) -> some View {
#if os(iOS)
        if #available(iOS 18.0, *) {
            matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
#else
        self
#endif
    }

    /// Zooms this pushed or presented view out of the view marked with
    /// `alikeZoomSource(id:in:)`. The system owns the timing, the interactive
    /// dismiss gesture, and the Reduce Motion fallback. Before iOS 18, and on
    /// macOS, the view is unchanged.
    @ViewBuilder
    public func alikeZoomTransition(sourceID: some Hashable, in namespace: Namespace.ID) -> some View {
#if os(iOS)
        if #available(iOS 18.0, *) {
            navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else {
            self
        }
#else
        self
#endif
    }
}
