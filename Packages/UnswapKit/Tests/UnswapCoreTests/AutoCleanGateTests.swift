import Testing
@testable import UnswapCore

struct AutoCleanGateTests {
    private let first = ProcessIdentity(pid: 100, startMicros: 1)
    private let second = ProcessIdentity(pid: 200, startMicros: 2)

    private func offer(_ gate: inout AutoCleanGate, _ ready: [ProcessIdentity]) -> Bool {
        !gate.freshIdentities(ready: ready).isEmpty
    }

    @Test func nothingReadyNeverCleans() {
        var gate = AutoCleanGate()
        #expect(!offer(&gate, []))
    }

    @Test func survivorIsNotOfferedAgain() {
        var gate = AutoCleanGate()
        #expect(offer(&gate, [first]))
        #expect(!offer(&gate, [first]))
        #expect(!offer(&gate, [first]))
    }

    @Test func newlyReadyIdentityTriggersAgain() {
        var gate = AutoCleanGate()
        #expect(offer(&gate, [first]))
        #expect(offer(&gate, [first, second]))
        #expect(!offer(&gate, [first, second]))
    }

    @Test func onlyNewlyReadyIdentitiesAreReturned() {
        var gate = AutoCleanGate()
        #expect(gate.freshIdentities(ready: [first]) == [first])
        // The survivor stays ready; the batch for the new daemon must not include it.
        #expect(gate.freshIdentities(ready: [first, second]) == [second])
    }

    @Test func reusedPidWithNewStartTimeCountsAsNew() {
        var gate = AutoCleanGate()
        #expect(offer(&gate, [first]))
        #expect(!offer(&gate, []))
        #expect(offer(&gate, [ProcessIdentity(pid: 100, startMicros: 9)]))
    }

    @Test func identityThatLeftAndReturnedIsOfferedAgain() {
        var gate = AutoCleanGate()
        #expect(offer(&gate, [first]))
        #expect(!offer(&gate, []))
        #expect(offer(&gate, [first]))
    }

    @Test func aBatchThatNeverStartedIsOfferedOnceMore() {
        var gate = AutoCleanGate()
        #expect(offer(&gate, [first, second]))
        gate.withdraw([first])
        // Held while its tool keeps respawning, then offered once; `second` was signaled and stays out.
        #expect(gate.freshIdentities(ready: [first, second], held: [first]).isEmpty)
        #expect(gate.freshIdentities(ready: [first, second]) == [first])
        #expect(!offer(&gate, [first, second]))
    }

    @Test func resetForgetsOfferedIdentities() {
        var gate = AutoCleanGate()
        #expect(offer(&gate, [first]))
        gate.reset()
        #expect(offer(&gate, [first]))
    }
}
