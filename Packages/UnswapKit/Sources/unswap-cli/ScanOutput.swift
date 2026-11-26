import Foundation
import UnswapSystem

func scan(_ options: ScanOptions) async throws {
    let sample = try await ScanSample.take(interval: options.interval, raw: options.raw, all: options.all)
    let memory = try await MemoryReader().read()
    let data = try sample.encodedJSON(memory: memory, raw: options.raw, all: options.all)
    try FileHandle.standardOutput.write(contentsOf: data)
    try FileHandle.standardOutput.write(contentsOf: Data([0x0A]))
}
