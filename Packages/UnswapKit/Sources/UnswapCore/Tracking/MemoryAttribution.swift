import Foundation

/// Memory that development processes of one tool hold together.
public struct ToolMemoryShare: Hashable, Sendable {
    public let tool: ToolID
    public let bytes: UInt64
    public let processCount: Int
    /// The part of `bytes` held by processes that are Safe to Clean right now.
    public let readyBytes: UInt64
}

/// "Why is memory tight": groups what development processes hold by tool. Pure; the App shows it.
public enum MemoryAttribution {
    public struct Item: Sendable {
        public let tool: ToolID
        public let bytes: UInt64
        public let processCount: Int
        public let ready: Bool

        public init(tool: ToolID, bytes: UInt64, processCount: Int, ready: Bool) {
            self.tool = tool
            self.bytes = bytes
            self.processCount = processCount
            self.ready = ready
        }
    }

    /// One share per tool, largest first (ties by tool ID so the order is stable between scans).
    public static func shares(_ items: [Item]) -> [ToolMemoryShare] {
        Dictionary(grouping: items, by: \.tool)
            .map { tool, members in
                ToolMemoryShare(
                    tool: tool,
                    bytes: members.reduce(0) { $0 &+ $1.bytes },
                    processCount: members.reduce(0) { $0 + $1.processCount },
                    readyBytes: members.filter(\.ready).reduce(0) { $0 &+ $1.bytes }
                )
            }
            .sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.tool.rawValue < $1.tool.rawValue }
    }
}
