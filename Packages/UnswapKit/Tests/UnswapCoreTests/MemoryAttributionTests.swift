import Testing
@testable import UnswapCore

struct MemoryAttributionTests {
    private let mib: UInt64 = 1 << 20

    @Test func groupsByToolLargestFirstWithReadyPart() {
        let shares = MemoryAttribution.shares([
            .init(tool: .node, bytes: 300 * mib, processCount: 1, ready: false),
            .init(tool: .gradle, bytes: 900 * mib, processCount: 1, ready: true),
            .init(tool: .gradle, bytes: 600 * mib, processCount: 1, ready: false),
            .init(tool: .mcp, bytes: 300 * mib, processCount: 4, ready: false)
        ])
        #expect(shares.map(\.tool) == [.gradle, .mcp, .node])  // equal sizes sort by ID
        #expect(shares[0].bytes == 1500 * mib)
        #expect(shares[0].readyBytes == 900 * mib)
        #expect(shares[0].processCount == 2)
        #expect(shares[1].processCount == 4)
        #expect(shares[2].readyBytes == 0)
    }

    @Test func leftoversGroupByTheAppThatLeftThem() {
        let shares = MemoryAttribution.leftovers([
            .init(tool: .mcp, bytes: 100 * mib, processCount: 2, ready: false, launcher: "claude"),
            .init(tool: .node, bytes: 50 * mib, processCount: 1, ready: false, launcher: "claude"),
            .init(tool: .mcp, bytes: 200 * mib, processCount: 1, ready: false, launcher: "Cursor"),
            .init(tool: .mcp, bytes: 900 * mib, processCount: 1, ready: false)
        ])
        #expect(shares.map(\.launcher) == ["Cursor", "claude"])
        #expect(shares[1].bytes == 150 * mib)
        #expect(shares[1].processCount == 3)
    }

    @Test func noProcessesNoShares() {
        #expect(MemoryAttribution.shares([]).isEmpty)
    }
}
