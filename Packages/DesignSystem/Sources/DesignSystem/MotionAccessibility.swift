import SwiftUI

// MARK: - Reduce Motion

/// The one place that decides what an animation or a transition becomes when
/// the person turns on Reduce Motion.
///
/// Views use the modifiers (`alikeAnimation`, `alikeTransition`), which read the
/// environment themselves. Code that already holds the flag, such as an action
/// that calls `withAnimation`, uses these functions.
public enum MotionPreference {
    /// The animation to run: `animation`, or `reduced` when Reduce Motion is on.
    ///
    /// `reduced` is `nil` by default, so the change happens without motion.
    public static func animation(
        _ animation: Animation?,
        reduced: Animation? = nil,
        reduceMotion: Bool
    ) -> Animation? {
        reduceMotion ? reduced : animation
    }

    /// The transition to use: `transition`, or `reduced` when Reduce Motion is on.
    ///
    /// `reduced` is `.opacity` by default: the content still fades, so the
    /// person sees that the state changed, but nothing moves or scales.
    public static func transition(
        _ transition: AnyTransition,
        reduced: AnyTransition = .opacity,
        reduceMotion: Bool
    ) -> AnyTransition {
        reduceMotion ? reduced : transition
    }
}

/// `withAnimation` that respects Reduce Motion.
@discardableResult
public func alikeWithAnimation<Result>(
    _ animation: Animation?,
    reduced: Animation? = nil,
    reduceMotion: Bool,
    _ body: () throws -> Result
) rethrows -> Result {
    try withAnimation(
        MotionPreference.animation(animation, reduced: reduced, reduceMotion: reduceMotion),
        body
    )
}

// MARK: - View Extensions

extension View {
    /// `.animation(_:value:)` that respects Reduce Motion.
    public func alikeAnimation(
        _ animation: Animation?,
        reduced: Animation? = nil,
        value: some Equatable
    ) -> some View {
        modifier(ReduceMotionAnimationModifier(animation: animation, reduced: reduced, value: value))
    }

    /// `.transition(_:)` that respects Reduce Motion.
    public func alikeTransition(
        _ transition: AnyTransition,
        reduced: AnyTransition = .opacity
    ) -> some View {
        modifier(ReduceMotionTransitionModifier(transition: transition, reduced: reduced))
    }
}

private struct ReduceMotionAnimationModifier<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let animation: Animation?
    let reduced: Animation?
    let value: Value

    func body(content: Content) -> some View {
        content.animation(
            MotionPreference.animation(animation, reduced: reduced, reduceMotion: reduceMotion),
            value: value
        )
    }
}

private struct ReduceMotionTransitionModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let transition: AnyTransition
    let reduced: AnyTransition

    func body(content: Content) -> some View {
        content.transition(
            MotionPreference.transition(transition, reduced: reduced, reduceMotion: reduceMotion)
        )
    }
}
