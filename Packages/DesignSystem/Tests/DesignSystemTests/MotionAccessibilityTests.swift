import SwiftUI
import Testing
@testable import DesignSystem

struct MotionAccessibilityTests {
    @Test func animationRunsWhenReduceMotionIsOff() {
        #expect(MotionPreference.animation(.appSmooth, reduceMotion: false) == .appSmooth)
    }

    @Test func animationIsRemovedWhenReduceMotionIsOn() {
        #expect(MotionPreference.animation(.appSmooth, reduceMotion: true) == nil)
    }

    @Test func reducedAnimationReplacesTheFullOneWhenReduceMotionIsOn() {
        let reduced = Animation.easeInOut(duration: 0.12)

        #expect(
            MotionPreference.animation(.appInteractiveFast, reduced: reduced, reduceMotion: true) == reduced
        )
        #expect(
            MotionPreference.animation(.appInteractiveFast, reduced: reduced, reduceMotion: false)
                == .appInteractiveFast
        )
    }

    @Test func withAnimationReturnsTheBodyResult() {
        let value = alikeWithAnimation(.appSmooth, reduceMotion: true) { 42 }

        #expect(value == 42)
    }
}
