import Testing
@testable import Details

@Suite("Preview-only notice")
struct PreviewOnlyNoticeStateTests {
    @Test("It latches on and stays while cells come and go")
    func latches() {
        var state = PreviewOnlyNoticeState()
        state.report(true)
        state.report(false)

        #expect(state.isShown)
    }

    @Test("A reconnection with no preview reported hides it at once")
    func reconnectionWithoutPreviewHides() {
        var state = PreviewOnlyNoticeState()
        state.report(true)
        state.report(false)

        state.reconnected()

        #expect(!state.isShown)
    }

    @Test("A reconnection with previews hides it when the tiles stop reporting them")
    func reconnectionWithPreviewHidesOnNextFalse() {
        var state = PreviewOnlyNoticeState()
        state.report(true)

        state.reconnected()
        #expect(state.isShown)
        state.report(false)
        #expect(!state.isShown)
        state.report(true)
        #expect(state.isShown)
        state.report(false)
        #expect(state.isShown)
    }
}
