import Testing
@testable import UnswapCore

@Test func identityIsHashable() {
    #expect(ProcessIdentity(pid: 1, startMicros: 2) == ProcessIdentity(pid: 1, startMicros: 2))
}
