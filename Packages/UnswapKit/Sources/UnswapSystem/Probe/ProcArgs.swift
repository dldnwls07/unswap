enum ProcArgs {
    static func parse(_ bytes: [UInt8]) -> [String]? {
        parse(bytes[...])
    }

    static func parse(_ bytes: ArraySlice<UInt8>) -> [String]? {
        let headerSize = MemoryLayout<Int32>.size
        guard bytes.count >= headerSize else { return nil }
        let count = Int(bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
        guard count >= 0, count <= bytes.count - headerSize else { return nil }
        guard count > 0 else { return [] }

        let pathStart = bytes.startIndex + headerSize
        guard let pathEnd = bytes[pathStart...].firstIndex(of: 0) else { return nil }
        // macOS aligns argv to the target's pointer size, relative to the start of the path.
        let pointerSize = MemoryLayout<UInt>.size
        let pathSize = pathEnd + 1 - pathStart
        let padding = (pointerSize - pathSize % pointerSize) % pointerSize
        var cursor = pathEnd + 1 + padding
        guard cursor <= bytes.endIndex, bytes[(pathEnd + 1)..<cursor].allSatisfy({ $0 == 0 }) else { return nil }

        var arguments: [String] = []
        arguments.reserveCapacity(count)
        for _ in 0..<count {
            guard cursor <= bytes.endIndex, let end = bytes[cursor...].firstIndex(of: 0) else { return nil }
            arguments.append(String(decoding: bytes[cursor..<end], as: Unicode.UTF8.self))
            cursor = end + 1
        }
        return arguments
    }
}
