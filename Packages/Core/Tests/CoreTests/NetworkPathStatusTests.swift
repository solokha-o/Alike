import Network
import Testing
@testable import Core

@Suite("Network path status")
struct NetworkPathStatusTests {
    @Test("The first status after launch is not a reconnection")
    func firstStatusIsNotAReconnection() {
        let status = NetworkPathStatus(startsMonitor: false)

        #expect(!status.receive(.satisfied))
        #expect(!status.isOffline)
    }

    @Test("Unknown counts as online")
    func unknownIsOnline() {
        #expect(!NetworkPathStatus(startsMonitor: false).isOffline)
    }

    @Test("Offline then satisfied is a reconnection; satisfied again is not")
    func reconnectionRules() {
        let status = NetworkPathStatus(startsMonitor: false)
        status.receive(.satisfied)

        #expect(!status.receive(.unsatisfied))
        #expect(status.isOffline)
        #expect(status.receive(.satisfied))
        #expect(!status.isOffline)
        #expect(!status.receive(.satisfied))
        status.receive(.requiresConnection)
        #expect(status.receive(.satisfied))
    }

    @Test("Each subscriber receives the reconnection")
    func subscribersReceiveReconnection() async {
        let status = NetworkPathStatus(startsMonitor: false)
        status.receive(.unsatisfied)
        var first = status.reconnections().makeAsyncIterator()
        var second = status.reconnections().makeAsyncIterator()

        status.receive(.satisfied)

        #expect(await first.next() != nil)
        #expect(await second.next() != nil)
    }
}
