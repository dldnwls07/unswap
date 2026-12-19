import Foundation
import UnswapCore
import UnswapSystem

func scan(_ options: ScanOptions) async throws {
    let sample = try await ScanSample.take(interval: options.interval, raw: options.raw, all: options.all)
    let memory = try await MemoryReader().read()
    guard options.json else {
        printScan(sample, memory: memory)
        return
    }
    let data = try sample.encodedJSON(memory: memory, raw: options.raw, all: options.all)
    try FileHandle.standardOutput.write(contentsOf: data)
    try FileHandle.standardOutput.write(contentsOf: Data([0x0A]))
}

private func printScan(_ sample: ScanSample, memory: MemoryStats) {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .memory
    formatter.allowsNonnumericFormatting = false
    func bytes(_ value: UInt64) -> String { formatter.string(fromByteCount: Int64(clamping: value)) }
    print("Memory: \(bytes(memory.usedBytes)) of \(bytes(memory.totalBytes)) used · "
        + "swap \(bytes(memory.swapUsedBytes)) · pressure \(memory.pressure.rawValue)")

    let found = sample.diagnoses.sorted { $0.key.pid < $1.key.pid }
    guard !found.isEmpty else {
        print("No development processes found.")
        return
    }
    for (id, diagnosis) in found {
        guard let process = sample.tree.processes[id.pid] else { continue }
        printSummary(process: process, diagnosis: diagnosis)
    }
    print("Run `unswap-cli explain <pid>` for the evidence behind a state.")
}
